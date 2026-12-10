from datetime import datetime, timezone
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push

router = APIRouter()


class BookingCreate(BaseModel):
    trip_id: UUID
    seat_id: UUID


class CancellationRequestCreate(BaseModel):
    reason: str = Field(min_length=3, max_length=1000)


class BookingResponse(BaseModel):
    id: UUID
    trip_id: UUID
    seat_id: UUID
    status: str
    amount_minor: int
    currency: str
    created_at: Any


async def _existing_idempotent_booking(
    session: AsyncSession, passenger_user_id: str, key: str
):
    result = await session.execute(
        text(
            """
            select id, trip_id, seat_id, status::text as status,
                   amount_minor, currency, created_at
            from public.bookings
            where passenger_user_id = :user_id and idempotency_key = :key
            """
        ),
        {"user_id": passenger_user_id, "key": key},
    )
    return result.mappings().one_or_none()


@router.get("/trips/{trip_id}/seats")
async def list_trip_seats(
    trip_id: UUID,
    _: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    """List seats and availability; expired ten-minute holds do not block seats."""
    trip_result = await session.execute(
        text("""
            select t.id, t.departure_at, t.fare_minor, t.currency, t.status::text as status
            from public.bus_trips t
            join public.vehicles v on v.id = t.vehicle_id and v.status = 'verified'
            join public.routes r on r.id = t.route_id and r.active = true
            where t.id = :trip_id and t.status in ('scheduled', 'boarding')
              and t.departure_at > now()
        """), {"trip_id": str(trip_id)}
    )
    trip = trip_result.mappings().first()
    if not trip:
        raise HTTPException(status_code=404, detail="Trip is not available")
    seats_result = await session.execute(
        text("""
            select s.id, s.seat_code,
                   not exists (
                       select 1 from public.bookings b
                       where b.trip_id = s.trip_id and b.seat_id = s.id
                         and (b.status = 'confirmed' or
                              (b.status = 'pending' and (
                                b.created_at >= now() - interval '10 minutes'
                                or exists (
                                  select 1 from public.payments p
                                  where p.booking_id = b.id
                                    and p.status::text = 'pending'
                                    and p.provider = 'bank_transfer'
                                    and p.expires_at > now()
                                )
                              )))
                   ) as available
            from public.trip_seats s
            where s.trip_id = :trip_id and s.active = true
            order by s.seat_code
        """), {"trip_id": str(trip_id)}
    )
    return {"trip": dict(trip), "items": [dict(row) for row in seats_result.mappings().all()]}


@router.post("", response_model=BookingResponse, status_code=status.HTTP_201_CREATED)
async def create_booking(
    payload: BookingCreate,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    idempotency_key: str = Header(alias="Idempotency-Key", min_length=8, max_length=128),
):
    """Create a ten-minute pending seat hold; payment is a separate workflow."""
    try:
        existing = await _existing_idempotent_booking(session, user["user_id"], idempotency_key)
        if existing:
            if str(existing["trip_id"]) != str(payload.trip_id) or str(existing["seat_id"]) != str(payload.seat_id):
                raise HTTPException(status_code=409, detail="Idempotency-Key was already used for a different booking")
            return dict(existing)

        # Lock the seat and trip resources so reservations serialize with cancellations and deactivation.
        seat_result = await session.execute(
            text(
                """
                select s.id, s.trip_id, s.active,
                       t.fare_minor, t.currency, t.status::text as trip_status,
                       t.departure_at
                from public.trip_seats s
                join public.bus_trips t on t.id = s.trip_id
                join public.vehicles v on v.id = t.vehicle_id and v.status = 'verified'
                join public.routes r on r.id = t.route_id and r.active = true
                where s.id = :seat_id and s.trip_id = :trip_id
                for update of s, t, v, r
                """
            ),
            {"seat_id": payload.seat_id, "trip_id": payload.trip_id},
        )
        seat = seat_result.mappings().one_or_none()
        if seat is None or not seat["active"]:
            await session.rollback()
            raise HTTPException(status_code=404, detail="Active seat was not found for this trip")
        if seat["trip_status"] not in {"scheduled", "boarding"} or seat["departure_at"] <= datetime.now(timezone.utc):
            await session.rollback()
            raise HTTPException(status_code=409, detail="This trip is not available for booking")

        # Close expired manual-transfer submissions before releasing their seats.
        await session.execute(
            text(
                """
                update public.bank_transfer_submissions s
                set status = 'rejected',
                    review_note = 'Transfer review window expired; submit a new booking.',
                    reviewed_at = now(),
                    updated_at = now()
                from public.payments p
                where p.id = s.payment_id
                  and p.provider = 'bank_transfer'
                  and p.status::text = 'pending'
                  and p.expires_at <= now()
                  and s.status = 'pending'
                  and s.booking_id in (
                    select id from public.bookings
                    where trip_id = :trip_id and seat_id = :seat_id
                      and status = 'pending'
                  )
                """
            ),
            {"trip_id": payload.trip_id, "seat_id": payload.seat_id},
        )
        await session.execute(
            text(
                """
                update public.payments p
                set status = 'failed', updated_at = now()
                where p.provider = 'bank_transfer'
                  and p.status::text = 'pending'
                  and p.expires_at <= now()
                  and p.booking_id in (
                    select id from public.bookings
                    where trip_id = :trip_id and seat_id = :seat_id
                      and status = 'pending'
                  )
                """
            ),
            {"trip_id": payload.trip_id, "seat_id": payload.seat_id},
        )

        # Expire stale pending holds for this seat while holding its row lock.
        await session.execute(
            text(
                """
                update public.bookings
                set status = 'cancelled', updated_at = now()
                where trip_id = :trip_id and seat_id = :seat_id
                  and status = 'pending'
                  and created_at < now() - interval '10 minutes'
                  and not exists (
                    select 1 from public.payments p
                    where p.booking_id = public.bookings.id
                      and p.status::text = 'pending'
                      and p.provider = 'bank_transfer'
                      and p.expires_at > now()
                  )
                """
            ),
            {"trip_id": payload.trip_id, "seat_id": payload.seat_id},
        )

        insert_result = await session.execute(
            text(
                """
                insert into public.bookings
                    (passenger_user_id, trip_id, seat_id, amount_minor, currency, idempotency_key)
                values
                    (:user_id, :trip_id, :seat_id, :amount_minor, :currency, :key)
                returning id, trip_id, seat_id, status::text as status,
                          amount_minor, currency, created_at
                """
            ),
            {
                "user_id": user["user_id"],
                "trip_id": payload.trip_id,
                "seat_id": payload.seat_id,
                "amount_minor": seat["fare_minor"],
                "currency": seat["currency"],
                "key": idempotency_key,
            },
        )
        booking = dict(insert_result.mappings().one())
        await create_notification(
            session, user_id=user["user_id"], notification_type="booking.hold_created",
            title="Seat temporarily reserved",
            body="Your seat is held for 10 minutes. Complete payment when a payment method is enabled.",
            data={"booking_id": str(booking["id"]), "trip_id": str(payload.trip_id)},
        )
        await session.commit()
        await dispatch_push(
            session, user["user_id"], "Seat temporarily reserved",
            "Your seat is held for 10 minutes. Complete payment when a payment method is enabled.",
            {"type": "booking.hold_created", "booking_id": str(booking["id"])},
        )
        return booking
    except HTTPException:
        raise
    except IntegrityError as exc:
        await session.rollback()
        # A simultaneous retry may have inserted the same idempotency key.
        try:
            existing = await _existing_idempotent_booking(session, user["user_id"], idempotency_key)
            if existing and str(existing["trip_id"]) == str(payload.trip_id) and str(existing["seat_id"]) == str(payload.seat_id):
                return dict(existing)
        except SQLAlchemyError:
            await session.rollback()
        raise HTTPException(status_code=409, detail="Seat is already reserved or idempotency key conflicts") from exc
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Booking service is temporarily unavailable") from exc


@router.get("/me")
async def list_my_bookings(
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    result = await session.execute(
        text(
            """
            select b.id, b.trip_id, b.seat_id, b.status::text as status,
                   b.amount_minor, b.currency, b.created_at,
                   t.departure_at, ts.seat_code,
                   cancellation.id::text as cancellation_request_id,
                   cancellation.status as cancellation_request_status,
                   cancellation.refund_amount_minor as cancellation_refund_amount_minor,
                   cancellation.refund_reference as cancellation_refund_reference,
                   (b.status = 'pending'
                     and b.created_at < now() - interval '10 minutes'
                     and not exists (
                       select 1 from public.payments p
                       where p.booking_id = b.id
                         and p.status::text = 'pending'
                         and p.provider = 'bank_transfer'
                         and p.expires_at > now()
                     )) as hold_expired
            from public.bookings b
            left join public.bus_trips t on t.id = b.trip_id
            left join public.trip_seats ts on ts.id = b.seat_id
            left join lateral (
                select cr.id, cr.status, cr.refund_amount_minor, cr.refund_reference
                from public.booking_cancellation_requests cr
                where cr.booking_id = b.id
                  and cr.passenger_user_id = :user_id
                order by cr.requested_at desc
                limit 1
            ) cancellation on true
            where b.passenger_user_id = :user_id
            order by b.created_at desc
            limit :limit offset :offset
            """
        ),
        {"user_id": user["user_id"], "limit": limit, "offset": offset},
    )
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/me/reminders")
async def list_my_trip_reminders(
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=20, ge=1, le=50),
):
    """List scheduled 24-hour and 2-hour reminders for this passenger's bookings."""
    result = await session.execute(
        text("""
            select r.id::text as id, r.booking_id::text as booking_id,
                   r.trip_id::text as trip_id, r.reminder_kind,
                   r.scheduled_for, r.sent_at, t.departure_at,
                   origin_city.name as origin_city,
                   destination_city.name as destination_city
            from public.trip_reminders r
            join public.bookings b on b.id = r.booking_id
            join public.bus_trips t on t.id = r.trip_id
            join public.routes route on route.id = t.route_id
            join public.stations origin_station on origin_station.id = route.origin_station_id
            join public.cities origin_city on origin_city.id = origin_station.city_id
            join public.stations destination_station on destination_station.id = route.destination_station_id
            join public.cities destination_city on destination_city.id = destination_station.city_id
            where r.passenger_user_id = :user_id
              and b.passenger_user_id = :user_id
              and b.status = 'confirmed'
            order by r.scheduled_for desc
            limit :limit
        """), {"user_id": user["user_id"], "limit": limit}
    )
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.post("/{booking_id}/cancel")
async def cancel_my_booking(
    booking_id: UUID,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    """Cancel an unpaid pending booking owned by the signed-in passenger.

    Confirmed bookings and bookings with an active/successful payment are not
    cancelled here; those require a provider-backed refund/reconciliation flow.
    """
    try:
        result = await session.execute(
            text(
                """
                select b.id::text as id, b.passenger_user_id::text as passenger_user_id,
                       b.status::text as status
                from public.bookings b
                where b.id = :booking_id
                for update
                """
            ),
            {"booking_id": str(booking_id)},
        )
        booking = result.mappings().first()
        if not booking:
            raise HTTPException(status_code=404, detail="Booking not found")
        if booking["passenger_user_id"] != str(user["user_id"]):
            raise HTTPException(status_code=403, detail="Booking does not belong to this passenger")
        if booking["status"] != "pending":
            raise HTTPException(status_code=409, detail="Only pending bookings can be cancelled here")

        payment_result = await session.execute(
            text(
                """
                select exists (
                    select 1 from public.payments p
                    where p.booking_id = :booking_id
                      and (
                        p.status::text in ('initiated', 'succeeded')
                        or (p.status::text = 'pending' and (p.expires_at is null or p.expires_at > now()))
                      )
                )
                """
            ),
            {"booking_id": str(booking_id)},
        )
        if payment_result.scalar():
            raise HTTPException(
                status_code=409,
                detail="A payment is in progress or succeeded; cancellation requires payment reconciliation",
            )

        await session.execute(
            text(
                """
                update public.bookings
                set status = 'cancelled', updated_at = now()
                where id = :booking_id and status::text = 'pending'
                """
            ),
            {"booking_id": str(booking_id)},
        )
        await create_notification(
            session, user_id=user["user_id"], notification_type="booking.cancelled",
            title="Seat hold cancelled", body="Your pending seat reservation has been cancelled.",
            data={"booking_id": str(booking_id)},
        )
        await session.commit()
        await dispatch_push(
            session, user["user_id"], "Seat hold cancelled",
            "Your pending seat reservation has been cancelled.",
            {"type": "booking.cancelled", "booking_id": str(booking_id)},
        )
        return {"id": booking["id"], "status": "cancelled"}
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Booking service is temporarily unavailable") from exc

@router.post("/{booking_id}/cancellation-requests", status_code=status.HTTP_201_CREATED)
async def request_paid_booking_cancellation(
    booking_id: UUID,
    body: CancellationRequestCreate,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    """Request cancellation of a paid booking; money is not refunded automatically."""
    if len(body.reason.strip()) < 3:
        raise HTTPException(status_code=422, detail="Please provide a cancellation reason of at least 3 characters")
    try:
        booking_result = await session.execute(text("""
            select b.id::text as id, b.passenger_user_id::text as passenger_user_id,
                   b.status::text as status, b.amount_minor, b.currency,
                   t.status::text as trip_status, t.departure_at
            from public.bookings b
            left join public.bus_trips t on t.id = b.trip_id
            where b.id = :booking_id
            for update of b
        """), {"booking_id": str(booking_id)})
        booking = booking_result.mappings().first()
        if not booking:
            raise HTTPException(status_code=404, detail="Booking not found")
        if booking["passenger_user_id"] != str(user["user_id"]):
            raise HTTPException(status_code=403, detail="Booking does not belong to this passenger")
        if booking["status"] != "confirmed":
            raise HTTPException(status_code=409, detail="Only confirmed paid bookings can use the cancellation review workflow")
        if booking["trip_status"] not in {"scheduled", "boarding"} or booking["departure_at"] is None or booking["departure_at"] <= datetime.now(timezone.utc):
            raise HTTPException(status_code=409, detail="This trip has started or departed; cancellation requests are closed")

        payment_result = await session.execute(text("""
            select id::text as id, amount_minor, currency
            from public.payments
            where booking_id = :booking_id and status::text = 'succeeded'
            order by created_at desc
            limit 1
            for update
        """), {"booking_id": str(booking_id)})
        payment = payment_result.mappings().first()
        if not payment:
            raise HTTPException(status_code=409, detail="No successful payment was found for this booking")

        existing_result = await session.execute(text("""
            select id::text as id, status, refund_amount_minor, currency,
                   requested_at, reviewed_at, completed_at
            from public.booking_cancellation_requests
            where booking_id = :booking_id
              and status in ('requested', 'approved', 'completed')
            order by requested_at desc
            limit 1
        """), {"booking_id": str(booking_id)})
        existing = existing_result.mappings().first()
        if existing:
            await session.commit()
            return {"id": existing["id"], "booking_id": str(booking_id), **dict(existing), "already_exists": True}

        if int(payment["amount_minor"]) != int(booking["amount_minor"]) or payment["currency"] != booking["currency"]:
            raise HTTPException(status_code=409, detail="Payment amount does not match the booking; manual reconciliation is required")

        inserted = await session.execute(text("""
            insert into public.booking_cancellation_requests
                (booking_id, payment_id, passenger_user_id, reason, refund_amount_minor, currency)
            values
                (:booking_id, :payment_id, :passenger_user_id, :reason, :amount_minor, :currency)
            returning id::text as id, status, refund_amount_minor, currency, requested_at
        """), {
            "booking_id": str(booking_id),
            "payment_id": payment["id"],
            "passenger_user_id": str(user["user_id"]),
            "reason": body.reason.strip(),
            "amount_minor": payment["amount_minor"],
            "currency": payment["currency"],
        })
        request_row = dict(inserted.mappings().one())
        await create_notification(
            session,
            user_id=user["user_id"],
            notification_type="booking.cancellation_requested",
            title="Cancellation request received",
            body="Your paid booking cancellation request is waiting for administrator review.",
            data={"booking_id": str(booking_id), "request_id": request_row["id"]},
        )
        await session.commit()
        await dispatch_push(
            session,
            user["user_id"],
            "Cancellation request received",
            "Your paid booking cancellation request is waiting for administrator review.",
            {"type": "booking.cancellation_requested", "booking_id": str(booking_id), "request_id": request_row["id"]},
        )
        return {"id": request_row["id"], "booking_id": str(booking_id), **request_row, "already_exists": False}
    except HTTPException:
        await session.rollback()
        raise
    except IntegrityError as exc:
        await session.rollback()
        raise HTTPException(status_code=409, detail="A cancellation request already exists for this booking") from exc
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Cancellation review service is temporarily unavailable") from exc

