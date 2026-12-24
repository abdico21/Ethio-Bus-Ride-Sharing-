import json
from datetime import datetime, timezone, timedelta
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_operator_owner, require_roles
from app.core.db import get_session
from app.notifications.service import dispatch_trip_status_push

router = APIRouter()


@router.get("/driver/trips")
async def list_driver_trips(
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
) -> dict[str, Any]:
    """List only trips assigned to the authenticated, active driver."""
    result = await session.execute(
        text("""
            select t.id, t.departure_at, t.arrival_estimate_at, t.status::text as status,
                   t.fare_minor, t.currency, t.route_id, t.vehicle_id,
                   v.plate_number, v.vehicle_type, v.seat_capacity,
                   origin.name as origin_station, origin_city.name as origin_city,
                   destination.name as destination_station, destination_city.name as destination_city,
                   (select count(*) from public.bookings b
                    where b.trip_id = t.id and b.status = 'confirmed') as confirmed_bookings
            from public.bus_trips t
            join public.vehicles v on v.id = t.vehicle_id
            join public.routes r on r.id = t.route_id
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            where t.driver_user_id = :user_id
            order by t.departure_at desc
            limit :limit offset :offset
        """),
        {"user_id": user["user_id"], "limit": limit, "offset": offset},
    )
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/operator/overview")
async def get_operator_overview(
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return organizations, fleet and trips belonging only to this operator owner."""
    result = await session.execute(
        text("""
            select op.id as operator_id, op.display_name, op.legal_name,
                   op.status::text as operator_status,
                   v.id as vehicle_id, v.plate_number, v.vehicle_type,
                   v.seat_capacity, v.status::text as vehicle_status,
                   t.id as trip_id, t.departure_at, t.status::text as trip_status,
                   origin_city.name as origin_city, destination_city.name as destination_city,
                   p.full_name as driver_name
            from public.operators op
            left join public.vehicles v on v.operator_id = op.id
            left join public.bus_trips t on t.vehicle_id = v.id
            left join public.profiles p on p.id = t.driver_user_id
            left join public.routes r on r.id = t.route_id
            left join public.stations origin on origin.id = r.origin_station_id
            left join public.cities origin_city on origin_city.id = origin.city_id
            left join public.stations destination on destination.id = r.destination_station_id
            left join public.cities destination_city on destination_city.id = destination.city_id
            where op.owner_user_id = :user_id
            order by t.departure_at desc nulls last, v.plate_number
        """),
        {"user_id": user["user_id"]},
    )
    rows = [dict(row) for row in result.mappings().all()]
    operators: dict[str, dict[str, Any]] = {}
    for row in rows:
        op_id = str(row["operator_id"])
        operator = operators.setdefault(op_id, {
            "id": op_id, "display_name": row["display_name"],
            "legal_name": row["legal_name"], "status": row["operator_status"],
            "vehicles": {},
        })
        if row["vehicle_id"]:
            vehicle_id = str(row["vehicle_id"])
            vehicle = operator["vehicles"].setdefault(vehicle_id, {
                "id": vehicle_id, "plate_number": row["plate_number"],
                "vehicle_type": row["vehicle_type"], "seat_capacity": row["seat_capacity"],
                "status": row["vehicle_status"], "trips": [],
            })
            if row["trip_id"]:
                vehicle["trips"].append({
                    "id": str(row["trip_id"]), "departure_at": row["departure_at"],
                    "status": row["trip_status"], "origin_city": row["origin_city"],
                    "destination_city": row["destination_city"], "driver_name": row["driver_name"],
                })
    return {"operators": [
        {**operator, "vehicles": list(operator["vehicles"].values())}
        for operator in operators.values()
    ]}


class OperatorTripCreate(BaseModel):
    route_id: UUID
    vehicle_id: UUID
    driver_user_id: UUID
    departure_at: datetime
    arrival_estimate_at: datetime | None = None
    fare_minor: int = Field(ge=0)
    seat_codes: list[str] = Field(min_length=1, max_length=100)


@router.get("/operator/scheduling-options")
async def get_operator_scheduling_options(
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return only this operator's eligible routes, verified vehicles and active drivers."""
    operator_result = await session.execute(text("""
        select id::text, display_name, status::text as status
        from public.operators where owner_user_id = :user_id
        order by created_at desc
    """), {"user_id": user["user_id"]})
    operators = [dict(row) for row in operator_result.mappings().all()]
    if not operators:
        return {"operators": [], "routes": [], "vehicles": [], "drivers": []}
    routes_result = await session.execute(text("""
        select r.id::text as id, r.operator_id::text as operator_id,
               origin.name as origin_station, oc.name as origin_city,
               destination.name as destination_station, dc.name as destination_city
        from public.routes r
        join public.stations origin on origin.id = r.origin_station_id
        join public.cities oc on oc.id = origin.city_id
        join public.stations destination on destination.id = r.destination_station_id
        join public.cities dc on dc.id = destination.city_id
        where r.active = true
          and (r.operator_id is null or exists (
              select 1 from public.operators owned
              where owned.id = r.operator_id and owned.owner_user_id = :user_id
          ))
        order by oc.name, origin.name, dc.name, destination.name
    """), {"user_id": user["user_id"]})
    vehicles_result = await session.execute(text("""
        select v.id::text as id, v.operator_id::text as operator_id,
               v.plate_number, v.vehicle_type, v.seat_capacity
        from public.vehicles v
        join public.operators op on op.id = v.operator_id
        where op.owner_user_id = :user_id
          and v.status = 'verified' and op.status = 'active'
        order by v.plate_number
    """), {"user_id": user["user_id"]})
    drivers_result = await session.execute(text("""
        select p.id::text as id, p.full_name
        from public.profiles p
        join public.user_roles ur on ur.user_id = p.id and ur.role = 'driver'
        where p.status = 'active'
        order by p.full_name
    """))
    return {
        "operators": operators,
        "routes": [dict(row) for row in routes_result.mappings().all()],
        "vehicles": [dict(row) for row in vehicles_result.mappings().all()],
        "drivers": [dict(row) for row in drivers_result.mappings().all()],
    }


@router.post("/operator/trips", status_code=201)
async def create_operator_trip(
    trip: OperatorTripCreate,
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Create a trip only for a vehicle owned by the authenticated operator."""
    if trip.departure_at.tzinfo is None or trip.departure_at.utcoffset() is None:
        raise HTTPException(422, "Departure time must include a timezone")
    if trip.arrival_estimate_at is not None:
        if trip.arrival_estimate_at.tzinfo is None or trip.arrival_estimate_at.utcoffset() is None:
            raise HTTPException(422, "Arrival estimate must include a timezone")
        if trip.arrival_estimate_at <= trip.departure_at:
            raise HTTPException(422, "Arrival estimate must be after departure")
    codes = [code.strip() for code in trip.seat_codes]
    if any(not code or len(code) > 20 for code in codes) or len(set(codes)) != len(codes):
        raise HTTPException(422, "Seat codes must be unique and 1–20 characters")

    eligible = await session.execute(text("""
        select r.id as route_id, v.id as vehicle_id, v.operator_id,
               v.seat_capacity, op.id as active_operator_id, d.id as driver_user_id
        from public.routes r
        join public.vehicles v on v.id = :vehicle_id
        join public.operators op on op.id = v.operator_id
        join public.profiles d on d.id = :driver_user_id
        join public.user_roles ur on ur.user_id = d.id and ur.role = 'driver'
        where r.id = :route_id
          and r.active = true
          and (r.operator_id is null or r.operator_id = v.operator_id)
          and v.status = 'verified'
          and op.status = 'active'
          and op.owner_user_id = :user_id
          and d.status = 'active'
        for update of r, v, op, d
    """), {"route_id": str(trip.route_id), "vehicle_id": str(trip.vehicle_id),
           "driver_user_id": str(trip.driver_user_id), "user_id": user["user_id"]})
    row = eligible.mappings().one_or_none()
    if row is None:
        raise HTTPException(422, "Choose an active route, your own verified vehicle, and an active driver.")
    if len(codes) != row["seat_capacity"]:
        raise HTTPException(422, f"Enter exactly {row['seat_capacity']} unique seat codes for this vehicle.")

    created = await session.execute(text("""
        insert into public.bus_trips
            (route_id, vehicle_id, driver_user_id, departure_at, arrival_estimate_at, fare_minor, currency)
        values
            (:route_id, :vehicle_id, :driver_user_id, :departure_at, :arrival_estimate_at, :fare_minor, 'ETB')
        returning id::text as id, route_id::text as route_id, vehicle_id::text as vehicle_id,
                  driver_user_id::text as driver_user_id, departure_at, arrival_estimate_at,
                  fare_minor, currency, status::text as status
    """), {"route_id": str(trip.route_id), "vehicle_id": str(trip.vehicle_id),
           "driver_user_id": str(trip.driver_user_id), "departure_at": trip.departure_at,
           "arrival_estimate_at": trip.arrival_estimate_at, "fare_minor": trip.fare_minor})
    created_row = dict(created.mappings().one())
    for code in codes:
        await session.execute(text("""
            insert into public.trip_seats (trip_id, seat_code) values (:trip_id, :seat_code)
        """), {"trip_id": created_row["id"], "seat_code": code})
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, 'operator.trip.created', 'bus_trip', :resource_id, cast(:metadata as jsonb))
    """), {"actor": user["user_id"], "resource_id": created_row["id"],
           "metadata": json.dumps({"seat_count": len(codes), "vehicle_id": str(trip.vehicle_id)})})
    await session.commit()
    return {**created_row, "seat_count": len(codes)}


class DriverTripStatusChange(BaseModel):
    status: str = Field(min_length=3, max_length=20)


@router.get("/driver/trips/{trip_id}/manifest")
async def get_driver_trip_manifest(
    trip_id: UUID,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return confirmed passengers for a trip assigned to this driver only."""
    trip_result = await session.execute(
        text("""
            select t.id::text as trip_id, t.status::text as trip_status,
                   t.departure_at, origin_city.name as origin_city,
                   destination_city.name as destination_city
            from public.bus_trips t
            join public.routes r on r.id = t.route_id
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            where t.id = :trip_id and t.driver_user_id = :user_id
        """),
        {"trip_id": str(trip_id), "user_id": user["user_id"]},
    )
    trip = trip_result.mappings().first()
    if not trip:
        raise HTTPException(status_code=404, detail="Assigned trip not found")

    passenger_result = await session.execute(
        text("""
            select b.id::text as booking_id, b.created_at as booked_at,
                   p.full_name as passenger_name, p.phone_e164 as passenger_phone,
                   ts.seat_code, t.public_ticket_code,
                   case when t.revoked_at is not null then 'revoked'
                        when accepted.id is not null then 'boarded'
                        when t.id is not null then 'issued'
                        else 'not_issued' end as ticket_status,
                   accepted.scanned_at as boarded_at
            from public.bookings b
            join public.bus_trips assigned_trip
              on assigned_trip.id = b.trip_id
             and assigned_trip.driver_user_id = :user_id
            join public.profiles p on p.id = b.passenger_user_id
            left join public.trip_seats ts on ts.id = b.seat_id
            left join public.tickets t on t.booking_id = b.id
            left join lateral (
                select s.id, s.scanned_at
                from public.ticket_scans s
                where s.ticket_id = t.id and s.result = 'accepted'
                order by s.scanned_at asc limit 1
            ) accepted on true
            where b.trip_id = :trip_id and b.status = 'confirmed'
            order by ts.seat_code nulls last, p.full_name
        """),
        {"trip_id": str(trip_id), "user_id": user["user_id"]},
    )
    passengers = [dict(row) for row in passenger_result.mappings().all()]
    return {"trip": dict(trip), "passengers": passengers,
            "total_confirmed": len(passengers),
            "boarded": sum(1 for item in passengers if item["ticket_status"] == "boarded")}


@router.patch("/driver/trips/{trip_id}/status")
async def change_driver_trip_status(
    trip_id: UUID,
    change: DriverTripStatusChange,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Advance an assigned trip through the driver-controlled lifecycle."""
    transitions = {
        "scheduled": {"boarding"},
        "boarding": {"in_progress"},
        "in_progress": {"completed"},
    }
    if change.status not in {"boarding", "in_progress", "completed"}:
        raise HTTPException(status_code=422, detail="Unsupported driver trip status")

    try:
        result = await session.execute(
            text("""
                select id::text as id, status::text as status
                from public.bus_trips
                where id = :trip_id and driver_user_id = :user_id
                for update
            """),
            {"trip_id": str(trip_id), "user_id": user["user_id"]},
        )
        trip = result.mappings().first()
        if not trip:
            raise HTTPException(status_code=404, detail="Assigned trip not found")
        current = trip["status"]
        if current == change.status:
            await session.commit()
            return {"trip_id": str(trip_id), "previous_status": current,
                    "status": current, "unchanged": True}
        if change.status not in transitions.get(current, set()):
            raise HTTPException(
                status_code=409,
                detail=f"Trip cannot move from {current} to {change.status}",
            )

        await session.execute(
            text("update public.bus_trips set status = :status where id = :trip_id"),
            {"status": change.status, "trip_id": str(trip_id)},
        )
        await session.execute(text("""
            insert into public.notifications (user_id, notification_type, title, body, data)
            select distinct b.passenger_user_id, 'trip.status_changed',
                   'Your bus trip has an update',
                   case :status
                     when 'boarding' then 'Boarding has started. Please be ready at the station.'
                     when 'in_progress' then 'Your bus has departed.'
                     when 'completed' then 'Your bus trip has been completed.'
                     else 'Your trip status changed.' end,
                   jsonb_build_object('trip_id', :trip_id, 'status', :status)
            from public.bookings b
            where b.trip_id = :trip_id and b.status = 'confirmed'
        """), {"trip_id": str(trip_id), "status": change.status})

        await session.execute(
            text("""
                insert into public.audit_logs
                    (actor_user_id, action, resource_type, resource_id, metadata)
                values (:actor, 'driver.trip.status_changed', 'bus_trip', :trip_id,
                        cast(:metadata as jsonb))
            """),
            {"actor": user["user_id"], "trip_id": str(trip_id),
             "metadata": json.dumps({"from": current, "to": change.status})},
        )
        await session.commit()
        await dispatch_trip_status_push(session, str(trip_id), change.status)
        return {"trip_id": str(trip_id), "previous_status": current,
                "status": change.status, "unchanged": False}
    except HTTPException:
        await session.rollback()
        raise
    except Exception as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Trip status update is temporarily unavailable") from exc


@router.get("/operator/trips/{trip_id}/manifest")
async def get_operator_trip_manifest(
    trip_id: UUID,
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return a read-only passenger and boarding view for an operator-owned trip."""
    trip_result = await session.execute(
        text("""
            select t.id::text as trip_id, t.status::text as trip_status,
                   t.departure_at, t.arrival_estimate_at, v.plate_number,
                   v.vehicle_type, v.seat_capacity, op.display_name as operator_name,
                   p.full_name as driver_name,
                   origin_city.name as origin_city,
                   destination_city.name as destination_city
            from public.bus_trips t
            join public.vehicles v on v.id = t.vehicle_id
            join public.operators op on op.id = v.operator_id
            left join public.profiles p on p.id = t.driver_user_id
            join public.routes r on r.id = t.route_id
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            where t.id = :trip_id and op.owner_user_id = :user_id
        """),
        {"trip_id": str(trip_id), "user_id": user["user_id"]},
    )
    trip = trip_result.mappings().first()
    if not trip:
        raise HTTPException(status_code=404, detail="Operator trip not found")

    passenger_result = await session.execute(
        text("""
            select b.id::text as booking_id, p.full_name as passenger_name,
                   p.phone_e164 as passenger_phone, ts.seat_code,
                   t.public_ticket_code,
                   case when t.revoked_at is not null then 'revoked'
                        when accepted.id is not null then 'boarded'
                        when t.id is not null then 'issued'
                        else 'not_issued' end as ticket_status,
                   accepted.scanned_at as boarded_at
            from public.bookings b
            join public.bus_trips owned_trip on owned_trip.id = b.trip_id
            join public.vehicles owned_vehicle on owned_vehicle.id = owned_trip.vehicle_id
            join public.operators owned_operator
              on owned_operator.id = owned_vehicle.operator_id
             and owned_operator.owner_user_id = :user_id
            join public.profiles p on p.id = b.passenger_user_id
            left join public.trip_seats ts on ts.id = b.seat_id
            left join public.tickets t on t.booking_id = b.id
            left join lateral (
                select s.id, s.scanned_at
                from public.ticket_scans s
                where s.ticket_id = t.id and s.result = 'accepted'
                order by s.scanned_at asc limit 1
            ) accepted on true
            where b.trip_id = :trip_id and b.status = 'confirmed'
            order by ts.seat_code nulls last, p.full_name
        """),
        {"trip_id": str(trip_id), "user_id": user["user_id"]},
    )
    passengers = [dict(row) for row in passenger_result.mappings().all()]
    return {
        "trip": dict(trip),
        "passengers": passengers,
        "total_confirmed": len(passengers),
        "boarded": sum(1 for item in passengers if item["ticket_status"] == "boarded"),
    }


class DriverLocationUpdate(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    accuracy_m: float | None = Field(default=None, ge=0, le=10000)
    speed_mps: float | None = Field(default=None, ge=0, le=150)
    bearing_degrees: float | None = Field(default=None, ge=0, lt=360)
    captured_at: datetime


@router.post("/driver/trips/{trip_id}/location")
async def report_driver_location(
    trip_id: UUID,
    location: DriverLocationUpdate,
    user: dict = Depends(require_roles("driver")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Store a fresh GPS point only for the authenticated driver's active trip."""
    captured = location.captured_at
    if captured.tzinfo is None:
        raise HTTPException(status_code=422, detail="captured_at must include a timezone")
    now = datetime.now(timezone.utc)
    captured = captured.astimezone(timezone.utc)
    if captured > now + timedelta(minutes=5) or captured < now - timedelta(minutes=10):
        raise HTTPException(status_code=422, detail="Location timestamp is outside the accepted window")

    try:
        trip_result = await session.execute(
            text("""
                select id::text as id, status::text as status
                from public.bus_trips
                where id = :trip_id and driver_user_id = :user_id
                for update
            """),
            {"trip_id": str(trip_id), "user_id": user["user_id"]},
        )
        trip = trip_result.mappings().first()
        if not trip:
            raise HTTPException(status_code=404, detail="Assigned trip not found")
        if trip["status"] not in {"boarding", "in_progress"}:
            raise HTTPException(status_code=409, detail="Location sharing is available only while boarding or in transit")

        recent_update = await session.execute(
            text("""
                select exists (
                    select 1
                    from public.trip_location_updates
                    where trip_id = :trip_id
                      and recorded_at >= now() - interval '5 seconds'
                ) as rate_limited
            """),
            {"trip_id": str(trip_id)},
        )
        if recent_update.mappings().first()["rate_limited"]:
            raise HTTPException(status_code=429, detail="Please wait before sending another location update")

        inserted = await session.execute(
            text("""
                insert into public.trip_location_updates
                    (trip_id, driver_user_id, latitude, longitude, accuracy_m,
                     speed_mps, bearing_degrees, captured_at)
                values (:trip_id, :driver, :latitude, :longitude, :accuracy,
                        :speed, :bearing, :captured_at)
                returning id::text as id, recorded_at
            """),
            {"trip_id": str(trip_id), "driver": user["user_id"],
             "latitude": location.latitude, "longitude": location.longitude,
             "accuracy": location.accuracy_m, "speed": location.speed_mps,
             "bearing": location.bearing_degrees, "captured_at": captured},
        )
        row = inserted.mappings().first()
        await session.commit()
        return {"accepted": True, "location_id": row["id"], "recorded_at": row["recorded_at"]}
    except HTTPException:
        await session.rollback()
        raise
    except Exception as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Location update is temporarily unavailable") from exc


@router.get("/passenger/bookings/{booking_id}/tracking")
async def get_passenger_trip_tracking(
    booking_id: UUID,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Expose a trip's latest location only to a passenger with a confirmed booking."""
    result = await session.execute(
        text("""
            select b.id::text as booking_id, t.id::text as trip_id,
                   t.status::text as trip_status, t.departure_at, t.arrival_estimate_at,
                   origin_city.name as origin_city, destination_city.name as destination_city,
                   latest.latitude, latest.longitude, latest.accuracy_m,
                   latest.speed_mps, latest.bearing_degrees,
                   latest.captured_at as location_captured_at,
                   latest.recorded_at as location_recorded_at
            from public.bookings b
            join public.bus_trips t on t.id = b.trip_id
            join public.routes r on r.id = t.route_id
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            left join lateral (
                select latitude, longitude, accuracy_m, speed_mps, bearing_degrees,
                       captured_at, recorded_at
                from public.trip_location_updates
                where trip_id = t.id
                order by captured_at desc limit 1
            ) latest on true
            where b.id = :booking_id and b.passenger_user_id = :user_id
              and b.status = 'confirmed'
        """),
        {"booking_id": str(booking_id), "user_id": user["user_id"]},
    )
    row = result.mappings().first()
    if not row:
        raise HTTPException(status_code=404, detail="Confirmed booking not found")
    data = dict(row)
    recorded = data.get("location_recorded_at")
    data["location_is_fresh"] = bool(recorded and recorded >= datetime.now(timezone.utc) - timedelta(minutes=2))
    # The scheduled arrival estimate is returned as stored; this API does not invent a live ETA.
    return data


@router.get("/operator/trips/{trip_id}/location")
async def get_operator_trip_location(
    trip_id: UUID,
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return the latest GPS point for a trip owned by this operator."""
    result = await session.execute(
        text("""
            select t.id::text as trip_id, t.status::text as trip_status,
                   t.arrival_estimate_at, latest.latitude, latest.longitude,
                   latest.accuracy_m, latest.speed_mps, latest.bearing_degrees,
                   latest.captured_at, latest.recorded_at
            from public.bus_trips t
            join public.vehicles v on v.id = t.vehicle_id
            join public.operators op on op.id = v.operator_id
            left join lateral (
                select latitude, longitude, accuracy_m, speed_mps, bearing_degrees,
                       captured_at, recorded_at
                from public.trip_location_updates
                where trip_id = t.id
                order by captured_at desc limit 1
            ) latest on true
            where t.id = :trip_id and op.owner_user_id = :user_id
        """),
        {"trip_id": str(trip_id), "user_id": user["user_id"]},
    )
    row = result.mappings().first()
    if not row:
        raise HTTPException(status_code=404, detail="Operator trip not found")
    data = dict(row)
    recorded = data.get("recorded_at")
    data["location_is_fresh"] = bool(recorded and recorded >= datetime.now(timezone.utc) - timedelta(minutes=2))
    return data
