from datetime import datetime, timezone
import json
from typing import Any, Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, status
from pydantic import BaseModel, Field, model_validator
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_operator_owner, require_roles
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push

router = APIRouter()


class SharedRideCreate(BaseModel):
    vehicle_id: UUID
    origin_label: str = Field(min_length=2, max_length=160)
    destination_label: str = Field(min_length=2, max_length=160)
    origin_latitude: float | None = Field(default=None, ge=-90, le=90)
    origin_longitude: float | None = Field(default=None, ge=-180, le=180)
    destination_latitude: float | None = Field(default=None, ge=-90, le=90)
    destination_longitude: float | None = Field(default=None, ge=-180, le=180)
    departure_at: datetime
    available_seats: int = Field(ge=1, le=60)
    fare_per_seat_minor: int = Field(ge=0, le=100_000_000)
    currency: Literal["ETB"] = "ETB"

    @model_validator(mode="after")
    def validate_coordinate_pairing(self):
        coordinates = (self.origin_latitude, self.origin_longitude, self.destination_latitude, self.destination_longitude)
        if any(value is not None for value in coordinates) and not all(value is not None for value in coordinates):
            raise ValueError("Provide all four coordinates or none")
        return self

    @model_validator(mode="after")
    def validate_departure(self):
        if self.departure_at.tzinfo is None:
            raise ValueError("departure_at must include a timezone")
        if self.departure_at <= datetime.now(timezone.utc):
            raise ValueError("departure_at must be in the future")
        return self



class SharedRideUpdate(BaseModel):
    origin_label: str | None = Field(default=None, min_length=2, max_length=160)
    destination_label: str | None = Field(default=None, min_length=2, max_length=160)
    origin_latitude: float | None = Field(default=None, ge=-90, le=90)
    origin_longitude: float | None = Field(default=None, ge=-180, le=180)
    destination_latitude: float | None = Field(default=None, ge=-90, le=90)
    destination_longitude: float | None = Field(default=None, ge=-180, le=180)
    departure_at: datetime | None = None
    available_seats: int | None = Field(default=None, ge=1, le=60)
    fare_per_seat_minor: int | None = Field(default=None, ge=0, le=100_000_000)

    @model_validator(mode="after")
    def validate_update(self):
        if not self.model_fields_set:
            raise ValueError("At least one field must be supplied")

        coordinate_fields = {
            "origin_latitude",
            "origin_longitude",
            "destination_latitude",
            "destination_longitude",
        }
        supplied_coordinates = coordinate_fields.intersection(self.model_fields_set)
        if supplied_coordinates and (
            supplied_coordinates != coordinate_fields
            or any(getattr(self, field) is None for field in coordinate_fields)
        ):
            raise ValueError("When updating coordinates, provide all four coordinates")

        if self.departure_at is not None:
            if self.departure_at.tzinfo is None or self.departure_at <= datetime.now(timezone.utc):
                raise ValueError("departure_at must be timezone-aware and in the future")
        return self


class RideRequestCreate(BaseModel):
    seats_requested: int = Field(ge=1, le=8)
    pickup_label: str = Field(min_length=2, max_length=160)
    dropoff_label: str = Field(min_length=2, max_length=160)


class RideRequestDecision(BaseModel):
    decision: Literal["accepted", "rejected"]


def _ride_row(row: Any) -> dict[str, Any]:
    return dict(row)


async def _write_shared_ride_audit(
    session: AsyncSession,
    *,
    actor_user_id: str,
    action: str,
    resource_type: str,
    resource_id: str,
    metadata: dict[str, Any] | None = None,
) -> None:
    """Persist a durable audit event in the existing audit_logs table."""
    await session.execute(
        text("""
            insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
            values (:actor_user_id, :action, :resource_type, :resource_id, cast(:metadata as jsonb))
        """),
        {
            "actor_user_id": actor_user_id,
            "action": action,
            "resource_type": resource_type,
            "resource_id": resource_id,
            "metadata": json.dumps(metadata or {}),
        },
    )


async def _shared_ride_oversight(session: AsyncSession, operator_owner_id: str | None = None) -> dict[str, Any]:
    result = await session.execute(
        text("""
            select r.id::text as id, r.origin_label, r.destination_label,
                   r.departure_at, r.available_seats, r.fare_per_seat_minor,
                   r.currency, r.status::text as status, r.driver_user_id::text as driver_user_id,
                   driver.full_name as driver_name, v.plate_number,
                   op.display_name as operator_name,
                   count(q.id)::int as request_count,
                   coalesce(sum(q.seats_requested) filter (where q.status = 'accepted'), 0)::int as accepted_seats,
                   count(q.id) filter (where q.status = 'requested')::int as pending_requests
            from public.shared_rides r
            join public.vehicles v on v.id = r.vehicle_id
            left join public.operators op on op.id = v.operator_id
            left join public.profiles driver on driver.id = r.driver_user_id
            left join public.ride_requests q on q.ride_id = r.id
            where (cast(:operator_owner_id as uuid) is null or op.owner_user_id = cast(:operator_owner_id as uuid))
            group by r.id, driver.full_name, v.plate_number, op.display_name
            order by r.departure_at desc
            limit 200
        """),
        {"operator_owner_id": operator_owner_id},
    )
    items = []
    for row in result.mappings().all():
        item = dict(row)
        item["seats_remaining"] = max(0, item["available_seats"] - item["accepted_seats"])
        items.append(item)
    return {"items": items, "count": len(items)}


@router.get("/oversight/operator")
async def operator_shared_ride_oversight(
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
):
    """Read-only shared rides belonging to vehicles in this operator's fleet."""
    return await _shared_ride_oversight(session, str(user["user_id"]))


@router.get("/oversight/admin")
async def admin_shared_ride_oversight(
    _: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
):
    """Read-only cross-platform shared-ride overview for administrators."""
    return await _shared_ride_oversight(session)


@router.get("/vehicles/me")
async def list_eligible_shared_ride_vehicles(
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(
        text("""
            select distinct v.id::text as id, v.plate_number, v.vehicle_type, v.seat_capacity
            from public.vehicles v
            where v.status = 'verified'
              and (
                  v.owner_user_id = :driver_id
                  or exists (
                      select 1 from public.bus_trips assigned
                      where assigned.vehicle_id = v.id
                        and assigned.driver_user_id = :driver_id
                        and assigned.status in ('scheduled', 'boarding')
                  )
              )
            order by v.plate_number
        """),
        {"driver_id": user["user_id"]},
    )
    return {"items": [_ride_row(row) for row in result.mappings().all()]}


@router.post("", status_code=status.HTTP_201_CREATED)
async def create_shared_ride(
    payload: SharedRideCreate,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    """Publish a shared-ride offer using a verified vehicle owned by this driver."""
    try:
        vehicle_result = await session.execute(
            text("""
                select id, seat_capacity
                from public.vehicles
                where id = :vehicle_id
                  and status = 'verified'
                  and (
                      owner_user_id = :driver_id
                      or exists (
                          select 1 from public.bus_trips assigned
                          where assigned.vehicle_id = vehicles.id
                            and assigned.driver_user_id = :driver_id
                            and assigned.status in ('scheduled', 'boarding')
                      )
                  )
                for update
            """),
            {"vehicle_id": str(payload.vehicle_id), "driver_id": user["user_id"]},
        )
        vehicle = vehicle_result.mappings().one_or_none()
        if vehicle is None:
            raise HTTPException(status_code=404, detail="Verified vehicle not found for this driver")
        if payload.available_seats > vehicle["seat_capacity"]:
            raise HTTPException(status_code=422, detail="Available seats exceed the vehicle capacity")

        result = await session.execute(
            text("""
                insert into public.shared_rides (
                    driver_user_id, vehicle_id, origin_label, destination_label,
                    origin_latitude, origin_longitude, destination_latitude, destination_longitude,
                    departure_at, available_seats, fare_per_seat_minor, currency, status
                ) values (
                    :driver_id, :vehicle_id, :origin_label, :destination_label,
                    :origin_latitude, :origin_longitude, :destination_latitude, :destination_longitude,
                    :departure_at, :available_seats, :fare, :currency, 'published'
                )
                returning id::text as id, status::text as status, departure_at,
                          available_seats, fare_per_seat_minor, currency
            """),
            {
                "driver_id": user["user_id"], "vehicle_id": str(payload.vehicle_id),
                "origin_label": payload.origin_label, "destination_label": payload.destination_label,
                "origin_latitude": payload.origin_latitude, "origin_longitude": payload.origin_longitude,
                "destination_latitude": payload.destination_latitude, "destination_longitude": payload.destination_longitude,
                "departure_at": payload.departure_at, "available_seats": payload.available_seats,
                "fare": payload.fare_per_seat_minor, "currency": payload.currency,
            },
        )
        ride = dict(result.mappings().one())
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action="shared_ride.created",
            resource_type="shared_ride", resource_id=ride["id"],
            metadata={"vehicle_id": str(payload.vehicle_id), "available_seats": payload.available_seats},
        )
        await session.commit()
        return ride
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Shared-ride service is temporarily unavailable") from exc


@router.get("/search")
async def search_shared_rides(
    _: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    origin_latitude: float | None = Query(default=None, ge=-90, le=90),
    origin_longitude: float | None = Query(default=None, ge=-180, le=180),
    destination_latitude: float | None = Query(default=None, ge=-90, le=90),
    destination_longitude: float | None = Query(default=None, ge=-180, le=180),
    origin_label: str | None = Query(default=None, min_length=2, max_length=160),
    destination_label: str | None = Query(default=None, min_length=2, max_length=160),
    departure_from: datetime = Query(...),
    departure_to: datetime = Query(...),
    radius_km: float = Query(default=10, gt=0, le=100),
    seats: int = Query(default=1, ge=1, le=8),
    limit: int = Query(default=30, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    """Find offers by matching city labels or GPS proximity."""
    coordinates = (origin_latitude, origin_longitude, destination_latitude, destination_longitude)
    has_coordinates = all(value is not None for value in coordinates)
    if any(value is not None for value in coordinates) and not has_coordinates:
        raise HTTPException(status_code=422, detail="Provide all four GPS coordinates or none")
    has_labels = bool(origin_label and destination_label)
    if not has_coordinates and not has_labels:
        raise HTTPException(status_code=422, detail="Choose origin and destination cities or provide all four GPS coordinates")
    if departure_from.tzinfo is None or departure_to.tzinfo is None or departure_to <= departure_from:
        raise HTTPException(status_code=422, detail="A valid timezone-aware departure window is required")
    result = await session.execute(
        text("""
            select r.id::text as id, r.driver_user_id::text as driver_user_id,
                   r.origin_label, r.destination_label, r.departure_at,
                   r.available_seats, r.fare_per_seat_minor, r.currency,
                   greatest(r.available_seats - coalesce(sum(q.seats_requested)
                       filter (where q.status = 'accepted'), 0), 0)::int as seats_remaining,
                   case when :has_coordinates and r.origin_latitude is not null
                       then 6371 * acos(least(1.0, greatest(-1.0,
                           sin(radians(r.origin_latitude)) * sin(radians(:origin_latitude))
                           + cos(radians(r.origin_latitude)) * cos(radians(:origin_latitude))
                           * cos(radians(r.origin_longitude - :origin_longitude))
                       ))) else null end as origin_distance_km,
                   case when :has_coordinates and r.destination_latitude is not null
                       then 6371 * acos(least(1.0, greatest(-1.0,
                           sin(radians(r.destination_latitude)) * sin(radians(:destination_latitude))
                           + cos(radians(r.destination_latitude)) * cos(radians(:destination_latitude))
                           * cos(radians(r.destination_longitude - :destination_longitude))
                       ))) else null end as destination_distance_km
            from public.shared_rides r
            join public.vehicles v on v.id = r.vehicle_id and v.status = 'verified'
            left join public.ride_requests q on q.ride_id = r.id
            where r.status = 'published'
              and r.departure_at between :departure_from and :departure_to
              and r.departure_at > now()
            group by r.id
            having r.available_seats - coalesce(sum(q.seats_requested)
                filter (where q.status = 'accepted'), 0) >= :seats
               and (
                   (:has_labels
                    and lower(trim(r.origin_label)) = lower(trim(:origin_label))
                    and lower(trim(r.destination_label)) = lower(trim(:destination_label)))
                   or
                   (:has_coordinates
                    and r.origin_latitude is not null and r.origin_longitude is not null
                    and r.destination_latitude is not null and r.destination_longitude is not null
                    and 6371 * acos(least(1.0, greatest(-1.0,
                        sin(radians(r.origin_latitude)) * sin(radians(:origin_latitude))
                        + cos(radians(r.origin_latitude)) * cos(radians(:origin_latitude))
                        * cos(radians(r.origin_longitude - :origin_longitude))
                    ))) <= :radius_km
                    and 6371 * acos(least(1.0, greatest(-1.0,
                        sin(radians(r.destination_latitude)) * sin(radians(:destination_latitude))
                        + cos(radians(r.destination_latitude)) * cos(radians(:destination_latitude))
                        * cos(radians(r.destination_longitude - :destination_longitude))
                    ))) <= :radius_km)
               )
            order by r.departure_at asc
            limit :limit offset :offset
        """),
        {
            "origin_latitude": origin_latitude, "origin_longitude": origin_longitude,
            "destination_latitude": destination_latitude, "destination_longitude": destination_longitude,
            "origin_label": origin_label, "destination_label": destination_label,
            "has_coordinates": has_coordinates, "has_labels": has_labels,
            "departure_from": departure_from, "departure_to": departure_to,
            "radius_km": radius_km, "seats": seats, "limit": limit, "offset": offset,
        },
    )
    return {"items": [_ride_row(row) for row in result.mappings().all()], "limit": limit, "offset": offset}

@router.get("/me")
async def list_my_shared_rides(
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=30, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    result = await session.execute(
        text("""
            select r.id::text as id, r.origin_label, r.destination_label,
                   r.origin_latitude, r.origin_longitude,
                   r.destination_latitude, r.destination_longitude,
                   r.departure_at, r.available_seats, r.fare_per_seat_minor,
                   r.currency, r.status::text as status,
                   greatest(r.available_seats - coalesce(sum(q.seats_requested)
                       filter (where q.status = 'accepted'), 0), 0)::int as seats_remaining
            from public.shared_rides r
            left join public.ride_requests q on q.ride_id = r.id
            where r.driver_user_id = :driver_id
            group by r.id
            order by r.departure_at desc
            limit :limit offset :offset
        """),
        {"driver_id": user["user_id"], "limit": limit, "offset": offset},
    )
    return {"items": [_ride_row(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.post("/{ride_id}/requests", status_code=status.HTTP_201_CREATED)
async def request_shared_ride(
    ride_id: UUID,
    payload: RideRequestCreate,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    idempotency_key: str = Header(alias="Idempotency-Key", min_length=8, max_length=128),
):
    try:
        # Serialize retries that use the same passenger-scoped idempotency key.
        # This lookup must happen before checking ride availability so a retry
        # can return the original result even if the ride was later cancelled.
        lock_key = f"{user['user_id']}:{idempotency_key}"
        await session.execute(
            text("select pg_advisory_xact_lock(hashtextextended(:lock_key, 0))"),
            {"lock_key": lock_key},
        )
        existing = await session.execute(
            text("""
                select id::text as id, ride_id::text as ride_id, seats_requested,
                       status, pickup_label, dropoff_label
                from public.ride_requests
                where passenger_user_id = :passenger_id and idempotency_key = :key
            """),
            {"passenger_id": user["user_id"], "key": idempotency_key},
        )
        previous = existing.mappings().one_or_none()
        if previous:
            if (
                str(previous["ride_id"]) != str(ride_id)
                or previous["seats_requested"] != payload.seats_requested
                or previous["pickup_label"] != payload.pickup_label
                or previous["dropoff_label"] != payload.dropoff_label
            ):
                raise HTTPException(status_code=409, detail="Idempotency-Key was used for a different ride request")
            await session.commit()
            return dict(previous)

        ride_result = await session.execute(
            text("""
                select id, driver_user_id::text as driver_user_id, available_seats,
                       departure_at, status::text as status
                from public.shared_rides where id = :ride_id
                for update
            """),
            {"ride_id": str(ride_id)},
        )
        ride = ride_result.mappings().one_or_none()
        if ride is None or ride["status"] != "published" or ride["departure_at"] <= datetime.now(timezone.utc):
            raise HTTPException(status_code=404, detail="Shared ride is not available")

        duplicate = await session.execute(
            text("""
                select id from public.ride_requests
                where ride_id = :ride_id and passenger_user_id = :passenger_id
                  and status in ('requested', 'accepted')
                limit 1
            """),
            {"ride_id": str(ride_id), "passenger_id": user["user_id"]},
        )
        if duplicate.first():
            raise HTTPException(status_code=409, detail="You already have an active request for this ride")

        capacity = await session.execute(
            text("""
                select coalesce(sum(seats_requested), 0)::int as allocated
                from public.ride_requests
                where ride_id = :ride_id and status = 'accepted'
            """),
            {"ride_id": str(ride_id)},
        )
        allocated = capacity.mappings().one()["allocated"]
        if payload.seats_requested > ride["available_seats"] - allocated:
            raise HTTPException(status_code=409, detail="Not enough seats remain on this ride")

        inserted = await session.execute(
            text("""
                insert into public.ride_requests (
                    ride_id, passenger_user_id, seats_requested, status,
                    pickup_label, dropoff_label, idempotency_key
                ) values (
                    :ride_id, :passenger_id, :seats, 'requested',
                    :pickup, :dropoff, :key
                )
                returning id::text as id, ride_id::text as ride_id,
                          seats_requested, status, pickup_label, dropoff_label, created_at
            """),
            {
                "ride_id": str(ride_id), "passenger_id": user["user_id"],
                "seats": payload.seats_requested, "pickup": payload.pickup_label,
                "dropoff": payload.dropoff_label, "key": idempotency_key,
            },
        )
        request = dict(inserted.mappings().one())
        await create_notification(
            session, user_id=ride["driver_user_id"], notification_type="shared_ride.requested",
            title="New shared-ride request", body="A passenger requested seats on your ride.",
            data={"ride_id": str(ride_id), "request_id": request["id"]},
        )
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action="ride_request.created",
            resource_type="ride_request", resource_id=request["id"],
            metadata={"ride_id": str(ride_id), "seats_requested": payload.seats_requested},
        )
        await session.commit()
        await dispatch_push(
            session, ride["driver_user_id"], "New shared-ride request",
            "A passenger requested seats on your ride.",
            {"type": "shared_ride.requested", "ride_id": str(ride_id), "request_id": request["id"]},
        )
        return request
    except HTTPException:
        await session.rollback()
        raise
    except IntegrityError as exc:
        await session.rollback()
        raise HTTPException(status_code=409, detail="Ride request conflicts with an existing request") from exc
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Shared-ride request service is temporarily unavailable") from exc


@router.get("/{ride_id}/requests")
async def list_ride_requests(
    ride_id: UUID,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(
        text("""
            select q.id::text as id, q.ride_id::text as ride_id,
                   q.passenger_user_id::text as passenger_user_id,
                   q.seats_requested, q.status, q.pickup_label, q.dropoff_label, q.created_at
            from public.ride_requests q
            join public.shared_rides r on r.id = q.ride_id
            where q.ride_id = :ride_id and r.driver_user_id = :driver_id
            order by q.created_at asc
        """),
        {"ride_id": str(ride_id), "driver_id": user["user_id"]},
    )
    return {"items": [_ride_row(row) for row in result.mappings().all()]}


@router.patch("/requests/{request_id}")
async def decide_ride_request(
    request_id: UUID,
    payload: RideRequestDecision,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    try:
        result = await session.execute(
            text("""
                select q.id, q.ride_id, q.passenger_user_id::text as passenger_user_id,
                       q.seats_requested, q.status, r.available_seats,
                       r.driver_user_id::text as driver_user_id, r.status::text as ride_status,
                       r.departure_at
                from public.ride_requests q
                join public.shared_rides r on r.id = q.ride_id
                where q.id = :request_id and r.driver_user_id = :driver_id
                for update of r, q
            """),
            {"request_id": str(request_id), "driver_id": user["user_id"]},
        )
        request = result.mappings().one_or_none()
        if request is None:
            raise HTTPException(status_code=404, detail="Ride request not found")
        if request["status"] != "requested":
            raise HTTPException(status_code=409, detail="Only pending requests can be decided")
        if request["ride_status"] != "published" or request["departure_at"] <= datetime.now(timezone.utc):
            raise HTTPException(status_code=409, detail="This ride is no longer accepting requests")

        if payload.decision == "accepted":
            capacity = await session.execute(
                text("""
                    select coalesce(sum(seats_requested), 0)::int as allocated
                    from public.ride_requests
                    where ride_id = :ride_id and status = 'accepted'
                """),
                {"ride_id": str(request["ride_id"])},
            )
            allocated = capacity.mappings().one()["allocated"]
            if request["seats_requested"] > request["available_seats"] - allocated:
                raise HTTPException(status_code=409, detail="Accepting this request would exceed ride capacity")

        updated = await session.execute(
            text("""
                update public.ride_requests set status = :decision
                where id = :request_id and status = 'requested'
                returning id::text as id, ride_id::text as ride_id,
                          passenger_user_id::text as passenger_user_id,
                          seats_requested, status, pickup_label, dropoff_label
            """),
            {"decision": payload.decision, "request_id": str(request_id)},
        )
        row = dict(updated.mappings().one())
        title = "Shared-ride request accepted" if payload.decision == "accepted" else "Shared-ride request declined"
        body = "Your shared-ride seats are confirmed." if payload.decision == "accepted" else "The driver declined your shared-ride request."
        await create_notification(
            session, user_id=request["passenger_user_id"], notification_type=f"shared_ride.{payload.decision}",
            title=title, body=body,
            data={"ride_id": str(request["ride_id"]), "request_id": str(request_id)},
        )
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action=f"ride_request.{payload.decision}",
            resource_type="ride_request", resource_id=str(request_id),
            metadata={"ride_id": str(request["ride_id"]), "passenger_user_id": request["passenger_user_id"],
                      "seats_requested": request["seats_requested"]},
        )
        await session.commit()
        await dispatch_push(
            session, request["passenger_user_id"], title, body,
            {"type": f"shared_ride.{payload.decision}", "ride_id": str(request["ride_id"]), "request_id": str(request_id)},
        )
        return row
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Shared-ride decision service is temporarily unavailable") from exc



@router.get("/requests/me")
async def list_my_ride_requests(
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=30, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    result = await session.execute(
        text("""
            select q.id::text as id, q.ride_id::text as ride_id,
                   q.seats_requested, q.status, q.pickup_label, q.dropoff_label,
                   q.created_at, r.origin_label, r.destination_label, r.departure_at,
                   r.fare_per_seat_minor, r.currency, r.status::text as ride_status
            from public.ride_requests q
            join public.shared_rides r on r.id = q.ride_id
            where q.passenger_user_id = :passenger_id
            order by q.created_at desc
            limit :limit offset :offset
        """),
        {"passenger_id": user["user_id"], "limit": limit, "offset": offset},
    )
    return {"items": [_ride_row(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/{ride_id}")
async def update_shared_ride(
    ride_id: UUID,
    payload: SharedRideUpdate,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    try:
        locked = await session.execute(
            text("""
                select r.id, r.available_seats, r.status::text as status, r.departure_at,
                       v.seat_capacity
                from public.shared_rides r
                join public.vehicles v on v.id = r.vehicle_id
                where r.id = :ride_id and r.driver_user_id = :driver_id
                for update of r
            """),
            {"ride_id": str(ride_id), "driver_id": user["user_id"]},
        )
        ride = locked.mappings().one_or_none()
        if ride is None:
            raise HTTPException(status_code=404, detail="Shared ride not found")
        if ride["status"] != "published" or ride["departure_at"] <= datetime.now(timezone.utc):
            raise HTTPException(status_code=409, detail="Only future published rides can be edited")

        active = await session.execute(
            text("""
                select 1 from public.ride_requests
                where ride_id = :ride_id and status in ('requested', 'accepted')
                limit 1
            """),
            {"ride_id": str(ride_id)},
        )
        if active.first():
            raise HTTPException(status_code=409, detail="A ride with active passenger requests cannot be edited")

        values = payload.model_dump()
        new_seats = values["available_seats"] if values["available_seats"] is not None else ride["available_seats"]
        if new_seats > ride["seat_capacity"]:
            raise HTTPException(status_code=422, detail="Available seats exceed the verified vehicle capacity")

        updated = await session.execute(
            text("""
                update public.shared_rides set
                    origin_label = coalesce(:origin_label, origin_label),
                    destination_label = coalesce(:destination_label, destination_label),
                    origin_latitude = coalesce(:origin_latitude, origin_latitude),
                    origin_longitude = coalesce(:origin_longitude, origin_longitude),
                    destination_latitude = coalesce(:destination_latitude, destination_latitude),
                    destination_longitude = coalesce(:destination_longitude, destination_longitude),
                    departure_at = coalesce(:departure_at, departure_at),
                    available_seats = coalesce(:available_seats, available_seats),
                    fare_per_seat_minor = coalesce(:fare_per_seat_minor, fare_per_seat_minor)
                where id = :ride_id and driver_user_id = :driver_id
                returning id::text as id, origin_label, destination_label, departure_at,
                          available_seats, fare_per_seat_minor, currency, status::text as status
            """),
            {**values, "ride_id": str(ride_id), "driver_id": user["user_id"]},
        )
        row = dict(updated.mappings().one())
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action="shared_ride.updated",
            resource_type="shared_ride", resource_id=str(ride_id),
            metadata={"changed_fields": sorted(k for k, v in values.items() if v is not None)},
        )
        await session.commit()
        return row
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Shared-ride update service is temporarily unavailable") from exc


@router.post("/{ride_id}/cancel")
async def cancel_shared_ride(
    ride_id: UUID,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
):
    try:
        locked = await session.execute(
            text("""
                select id, status::text as status
                from public.shared_rides
                where id = :ride_id and driver_user_id = :driver_id
                for update
            """),
            {"ride_id": str(ride_id), "driver_id": user["user_id"]},
        )
        ride = locked.mappings().one_or_none()
        if ride is None:
            raise HTTPException(status_code=404, detail="Shared ride not found")
        if ride["status"] != "published":
            raise HTTPException(status_code=409, detail="Only published rides can be cancelled")

        pending = await session.execute(
            text("""
                select id::text as id, passenger_user_id::text as passenger_user_id
                from public.ride_requests
                where ride_id = :ride_id and status in ('requested', 'accepted')
            """),
            {"ride_id": str(ride_id)},
        )
        affected = pending.mappings().all()
        await session.execute(
            text("update public.shared_rides set status = 'cancelled' where id = :ride_id"),
            {"ride_id": str(ride_id)},
        )
        await session.execute(
            text("""
                update public.ride_requests set status = 'cancelled'
                where ride_id = :ride_id and status in ('requested', 'accepted')
            """),
            {"ride_id": str(ride_id)},
        )
        for item in affected:
            await create_notification(
                session, user_id=item["passenger_user_id"],
                notification_type="shared_ride.cancelled",
                title="Shared ride cancelled",
                body="The driver cancelled this shared ride.",
                data={"ride_id": str(ride_id), "request_id": item["id"]},
            )
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action="shared_ride.cancelled",
            resource_type="shared_ride", resource_id=str(ride_id),
            metadata={"affected_requests": len(affected)},
        )
        await session.commit()
        for item in affected:
            await dispatch_push(
                session, item["passenger_user_id"], "Shared ride cancelled",
                "The driver cancelled this shared ride.",
                {"type": "shared_ride.cancelled", "ride_id": str(ride_id), "request_id": item["id"]},
            )
        return {"id": str(ride_id), "status": "cancelled", "passengers_notified": len(affected)}
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Shared-ride cancellation is temporarily unavailable") from exc


@router.delete("/requests/{request_id}")
async def cancel_ride_request(
    request_id: UUID,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    try:
        result = await session.execute(
            text("""
                select id::text as id, status
                from public.ride_requests
                where id = :request_id and passenger_user_id = :passenger_id
                for update
            """),
            {"request_id": str(request_id), "passenger_id": user["user_id"]},
        )
        request = result.mappings().one_or_none()
        if request is None:
            raise HTTPException(status_code=404, detail="Ride request not found")
        if request["status"] not in {"requested", "accepted"}:
            raise HTTPException(status_code=409, detail="This request can no longer be cancelled")
        await session.execute(
            text("update public.ride_requests set status = 'cancelled' where id = :request_id"),
            {"request_id": str(request_id)},
        )
        await _write_shared_ride_audit(
            session, actor_user_id=user["user_id"], action="ride_request.cancelled",
            resource_type="ride_request", resource_id=str(request_id),
            metadata={"passenger_user_id": user["user_id"]},
        )
        await session.commit()
        return {"id": request["id"], "status": "cancelled"}
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Ride request cancellation is temporarily unavailable") from exc
