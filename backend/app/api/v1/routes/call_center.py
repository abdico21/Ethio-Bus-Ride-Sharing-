from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session
from app.api.v1.routes.bookings import BookingCreate, create_booking

router = APIRouter()


def validate_request_transition(current: str, requested: str) -> None:
    allowed = {
        "requested": {"assigned", "cancelled"},
        "assigned": {"in_progress", "cancelled"},
        "in_progress": {"completed", "cancelled"},
    }
    if requested not in allowed.get(current, set()):
        raise HTTPException(status_code=409, detail="Assistance request status transition is not allowed")


def validate_assisted_booking_consent(trip_id: UUID | None, consent: bool) -> None:
    if trip_id is not None and not consent:
        raise HTTPException(status_code=400, detail="Separate consent is required before staff can place a seat hold")


def validate_request_assignment(assigned_to: UUID | None, actor_id: UUID) -> None:
    if assigned_to is not None and assigned_to != actor_id:
        raise HTTPException(status_code=403, detail="This request is assigned to another staff member")


class AssistanceRequestCreate(BaseModel):
    trip_id: UUID | None = None
    request_note: str = Field(min_length=3, max_length=1000)
    consent_to_staff_contact: bool
    consent_to_assisted_booking: bool = False


class AssistedBookingCreate(BaseModel):
    seat_id: UUID


class AssistanceRequestUpdate(BaseModel):
    status: str = Field(pattern=r"^(assigned|in_progress|completed|cancelled)$")
    staff_note: str | None = Field(default=None, max_length=1000)


class CallCenterStaffGrant(BaseModel):
    user_id: UUID


async def _require_call_center_staff(session: AsyncSession, user_id: str) -> None:
    result = await session.execute(text("""
        select 1 from public.call_center_staff s
        join public.profiles p on p.id = s.user_id
        where s.user_id = :user_id and p.status = 'active'
    """), {"user_id": user_id})
    if result.first() is None:
        raise HTTPException(status_code=403, detail="Call-center staff permission required")


@router.post("/requests", status_code=201)
async def create_assistance_request(
    payload: AssistanceRequestCreate,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    if not payload.consent_to_staff_contact:
        raise HTTPException(status_code=400, detail="Consent is required for call-center assistance")
    validate_assisted_booking_consent(payload.trip_id, payload.consent_to_assisted_booking)
    recent = await session.execute(text("""
        select count(*) from public.call_center_requests
        where passenger_user_id = :passenger
          and created_at >= now() - interval '1 hour'
    """), {"passenger": user["user_id"]})
    if recent.scalar_one() >= 3:
        raise HTTPException(status_code=429, detail="Please wait before submitting another assistance request")
    if payload.trip_id is not None:
        trip = await session.execute(text("""
            select 1 from public.bus_trips
            where id = :trip_id and status in ('scheduled','boarding')
              and departure_at > now()
        """), {"trip_id": str(payload.trip_id)})
        if trip.first() is None:
            raise HTTPException(status_code=404, detail="Upcoming trip was not found")
    result = await session.execute(text("""
        insert into public.call_center_requests
          (passenger_user_id, trip_id, request_note, consented_at, booking_consented_at)
        values (:passenger, :trip_id, :note, now(), case when :booking_consent then now() else null end)
        returning id::text as id, trip_id::text as trip_id, request_note,
                  status, created_at, updated_at
    """), {"passenger": user["user_id"], "trip_id": str(payload.trip_id) if payload.trip_id else None,
           "note": payload.request_note.strip(), "booking_consent": payload.consent_to_assisted_booking})
    request = dict(result.mappings().one())
    await session.execute(text("""
        insert into public.call_center_audit_events
          (actor_user_id, request_id, action, new_status)
        values (:actor, :request_id, 'request_created', 'requested')
    """), {"actor": user["user_id"], "request_id": request["id"]})
    await session.commit()
    return request


@router.get("/requests/mine")
async def list_my_assistance_requests(
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=30, ge=1, le=100),
):
    result = await session.execute(text("""
        select id::text as id, trip_id::text as trip_id, request_note,
               status, booking_id::text as booking_id, created_at, updated_at
        from public.call_center_requests
        where passenger_user_id = :passenger
        order by created_at desc limit :limit
    """), {"passenger": user["user_id"], "limit": limit})
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.get("/requests")
async def list_call_center_queue(
    user: dict = Depends(require_roles("admin", "operator")),
    session: AsyncSession = Depends(get_session),
    status: str | None = Query(default=None, pattern=r"^(requested|assigned|in_progress|booking_in_progress|booking_created|completed|cancelled)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    await _require_call_center_staff(session, user["user_id"])
    result = await session.execute(text("""
        select r.id::text as id, r.passenger_user_id::text as passenger_user_id,
               p.full_name as passenger_name, p.phone_e164, r.trip_id::text as trip_id,
               r.request_note, r.status, r.assigned_to::text as assigned_to,
               r.staff_note, r.booking_id::text as booking_id, r.booking_seat_id::text as booking_seat_id, r.created_at, r.updated_at
        from public.call_center_requests r
        join public.profiles p on p.id = r.passenger_user_id
        where (:status is null or r.status = :status)
        order by case r.status when 'requested' then 0 when 'assigned' then 1
                 when 'in_progress' then 2 else 3 end, r.created_at asc
        limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(row) for row in result.mappings().all()],
            "limit": limit, "offset": offset}


@router.get("/requests/{request_id}/seats")
async def list_assisted_booking_seats(
    request_id: UUID,
    user: dict = Depends(require_roles("admin", "operator")),
    session: AsyncSession = Depends(get_session),
):
    await _require_call_center_staff(session, user["user_id"])
    request_result = await session.execute(text("""
        select r.trip_id, r.status, r.assigned_to, r.booking_seat_id, r.booking_consented_at
        from public.call_center_requests r
        where r.id = :id
    """), {"id": str(request_id)})
    request = request_result.mappings().one_or_none()
    if request is None:
        raise HTTPException(status_code=404, detail="Assistance request not found")
    if request["assigned_to"] != UUID(user["user_id"]):
        raise HTTPException(status_code=403, detail="This request is assigned to another staff member")
    if request["trip_id"] is None:
        raise HTTPException(status_code=409, detail="This assistance request has no trip selected")
    if request["booking_consented_at"] is None:
        raise HTTPException(status_code=403, detail="Passenger has not consented to an assisted seat booking")
    if request["status"] not in {"assigned", "in_progress", "booking_in_progress"}:
        raise HTTPException(status_code=409, detail="Request is not ready for assisted booking")
    trip_result = await session.execute(text("""
        select t.id::text as id, t.departure_at, t.fare_minor, t.currency, t.status::text as status
        from public.bus_trips t
        join public.vehicles v on v.id = t.vehicle_id and v.status = 'verified'
        join public.routes r on r.id = t.route_id and r.active = true
        where t.id = :trip_id and t.status in ('scheduled','boarding')
          and t.departure_at > now()
    """), {"trip_id": str(request["trip_id"])})
    trip = trip_result.mappings().one_or_none()
    if trip is None:
        raise HTTPException(status_code=409, detail="The requested trip is no longer available")
    seats_result = await session.execute(text("""
        select s.id::text as id, s.seat_code,
               (s.id = :retry_seat_id) as retry_selected,
               (s.id = :retry_seat_id or not exists (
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
               )) as available
        from public.trip_seats s
        where s.trip_id = :trip_id and s.active = true
        order by s.seat_code
    """), {"trip_id": str(request["trip_id"]), "retry_seat_id": request["booking_seat_id"]})
    return {"trip": dict(trip), "retry_selected_seat_id": str(request["booking_seat_id"]) if request["booking_seat_id"] else None, "items": [dict(row) for row in seats_result.mappings().all()]}


@router.post("/requests/{request_id}/book", status_code=201)
async def create_assisted_booking(
    request_id: UUID,
    payload: AssistedBookingCreate,
    user: dict = Depends(require_roles("admin", "operator")),
    session: AsyncSession = Depends(get_session),
    idempotency_key: str = Header(alias="Idempotency-Key", min_length=8, max_length=128),
):
    await _require_call_center_staff(session, user["user_id"])
    current = await session.execute(text("""
        select id, passenger_user_id, trip_id, status, assigned_to, booking_consented_at,
               booking_id, booking_idempotency_key, booking_seat_id
        from public.call_center_requests
        where id = :id for update
    """), {"id": str(request_id)})
    request = current.mappings().one_or_none()
    if request is None:
        raise HTTPException(status_code=404, detail="Assistance request not found")
    if request["assigned_to"] != UUID(user["user_id"]):
        raise HTTPException(status_code=403, detail="This request is assigned to another staff member")
    if request["booking_id"] is not None:
        result = await session.execute(text("""
            select id::text as id, trip_id::text as trip_id, seat_id::text as seat_id,
                   status::text as status, amount_minor, currency, created_at
            from public.bookings where id = :id
        """), {"id": str(request["booking_id"])})
        booking = result.mappings().one()
        await session.commit()
        return {"booking": dict(booking), "already_created": True}
    if request["trip_id"] is None:
        raise HTTPException(status_code=409, detail="This assistance request has no trip selected")
    if request["booking_consented_at"] is None:
        raise HTTPException(status_code=403, detail="Passenger has not consented to an assisted seat booking")
    if request["status"] not in {"assigned", "in_progress", "booking_in_progress"}:
        raise HTTPException(status_code=409, detail="Request is not ready for assisted booking")
    if request["status"] == "booking_in_progress":
        if request["booking_idempotency_key"] != idempotency_key:
            raise HTTPException(status_code=409, detail="A booking attempt is already in progress; retry with its original idempotency key")
        if request["booking_seat_id"] != payload.seat_id:
            raise HTTPException(status_code=409, detail="Retry must use the originally selected seat")

    passenger = await session.execute(text("""
        select p.id::text as id
        from public.profiles p
        join public.user_roles ur on ur.user_id = p.id and ur.role = 'passenger'
        where p.id = :passenger and p.status = 'active'
    """), {"passenger": str(request["passenger_user_id"])})
    if passenger.first() is None:
        raise HTTPException(status_code=409, detail="Passenger account is not active or is not eligible to book")

    if request["status"] != "booking_in_progress":
        await session.execute(text("""
            update public.call_center_requests
            set status = 'booking_in_progress', booking_idempotency_key = :key,
                booking_seat_id = :seat_id, updated_at = now()
            where id = :id
        """), {"id": str(request_id), "key": idempotency_key, "seat_id": str(payload.seat_id)})
        await session.execute(text("""
            insert into public.call_center_audit_events
              (actor_user_id, request_id, action, old_status, new_status)
            values (:actor, :request_id, 'request_updated', :old_status, 'booking_in_progress')
        """), {"actor": user["user_id"], "request_id": str(request_id),
               "old_status": request["status"]})
        await session.commit()

    try:
        booking = await create_booking(
            payload=BookingCreate(trip_id=request["trip_id"], seat_id=payload.seat_id),
            user={"user_id": str(request["passenger_user_id"])},
            session=session,
            idempotency_key=idempotency_key,
        )
    except Exception:
        await session.rollback()
        await session.execute(text("""
            update public.call_center_requests
            set status = 'in_progress', booking_idempotency_key = null,
                booking_seat_id = null, updated_at = now()
            where id = :id and status = 'booking_in_progress'
        """), {"id": str(request_id)})
        await session.commit()
        raise

    await session.execute(text("""
        update public.call_center_requests
        set status = 'booking_created', booking_id = :booking_id,
            completed_at = now(), updated_at = now()
        where id = :id and status = 'booking_in_progress'
    """), {"id": str(request_id), "booking_id": str(booking["id"])})
    await session.execute(text("""
        insert into public.call_center_audit_events
          (actor_user_id, request_id, action, old_status, new_status)
        values (:actor, :request_id, 'request_updated', 'booking_in_progress', 'booking_created')
    """), {"actor": user["user_id"], "request_id": str(request_id)})
    await session.commit()
    return {"booking": booking, "already_created": False}


@router.patch("/requests/{request_id}")
async def update_call_center_request(
    request_id: UUID,
    payload: AssistanceRequestUpdate,
    user: dict = Depends(require_roles("admin", "operator")),
    session: AsyncSession = Depends(get_session),
):
    await _require_call_center_staff(session, user["user_id"])
    current = await session.execute(text("""
        select id, status, assigned_to from public.call_center_requests
        where id = :id for update
    """), {"id": str(request_id)})
    row = current.mappings().one_or_none()
    if row is None:
        raise HTTPException(status_code=404, detail="Assistance request not found")
    validate_request_assignment(row["assigned_to"], UUID(user["user_id"]))
    new_status = payload.status
    validate_request_transition(row["status"], new_status)
    assigned_to = user["user_id"] if new_status in {"assigned", "in_progress"} else row["assigned_to"]
    if new_status == "completed":
        assigned_to = row["assigned_to"] or user["user_id"]
    result = await session.execute(text("""
        update public.call_center_requests
        set status = :status, assigned_to = :assigned_to,
            staff_note = :staff_note,
            completed_at = case when :status = 'completed' then now() else null end,
            updated_at = now()
        where id = :id
        returning id::text as id, status, assigned_to::text as assigned_to,
                  staff_note, updated_at, completed_at
    """), {"id": str(request_id), "status": new_status,
           "assigned_to": assigned_to, "staff_note": payload.staff_note})
    updated = dict(result.mappings().one())
    await session.execute(text("""
        insert into public.call_center_audit_events
          (actor_user_id, request_id, action, old_status, new_status)
        values (:actor, :request_id, 'request_updated', :old_status, :new_status)
    """), {"actor": user["user_id"], "request_id": str(request_id),
           "old_status": row["status"], "new_status": new_status})
    await session.commit()
    return updated


@router.post("/staff", status_code=201)
async def grant_call_center_staff(
    payload: CallCenterStaffGrant,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
):
    target = await session.execute(text("""
        select p.id from public.profiles p
        where p.id = :user_id and p.status = 'active'
          and exists (
              select 1 from public.user_roles ur
              where ur.user_id = p.id and ur.role in ('admin','operator')
          )
    """), {"user_id": str(payload.user_id)})
    if target.first() is None:
        raise HTTPException(status_code=404, detail="Active staff account was not found")
    await session.execute(text("""
        insert into public.call_center_staff(user_id, granted_by)
        values (:user_id, :admin)
        on conflict (user_id) do nothing
    """), {"user_id": str(payload.user_id), "admin": admin["user_id"]})
    await session.execute(text("""
        insert into public.call_center_audit_events(actor_user_id, target_user_id, action)
        values (:actor, :target, 'staff_granted')
    """), {"actor": admin["user_id"], "target": str(payload.user_id)})
    await session.commit()
    return {"user_id": str(payload.user_id), "permission": "call_center_staff"}


@router.delete("/staff/{user_id}", status_code=204)
async def revoke_call_center_staff(
    user_id: UUID,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
):
    await session.execute(text("delete from public.call_center_staff where user_id = :user_id"),
                          {"user_id": str(user_id)})
    await session.execute(text("""
        insert into public.call_center_audit_events(actor_user_id, target_user_id, action)
        values (:actor, :target, 'staff_revoked')
    """), {"actor": admin["user_id"], "target": str(user_id)})
    await session.commit()
