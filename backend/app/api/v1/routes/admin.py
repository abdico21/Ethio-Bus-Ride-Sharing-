from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push
from app.ethiopia_city_directory import ETHIOPIA_CITIES

router = APIRouter()


class StatusChange(BaseModel):
    status: str = Field(min_length=3, max_length=20)
    reason: str | None = Field(default=None, max_length=500)


class RefundReviewAction(BaseModel):
    action: str = Field(pattern="^(approve|reject|complete)$")
    admin_note: str | None = Field(default=None, max_length=1000)
    refund_reference: str | None = Field(default=None, min_length=6, max_length=128)

    @field_validator("refund_reference", mode="before")
    @classmethod
    def normalize_refund_reference(cls, value: Any) -> Any:
        if isinstance(value, str):
            return value.strip()
        return value


async def _audit(session: AsyncSession, actor: str, action: str, kind: str, resource_id: str, metadata: dict[str, Any]) -> None:
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, :action, :kind, :resource_id, cast(:metadata as jsonb))
    """), {"actor": actor, "action": action, "kind": kind, "resource_id": resource_id,
           "metadata": __import__('json').dumps(metadata)})


@router.get("/dashboard")
async def dashboard(
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    counts = await session.execute(text("""
        select
          (select count(*) from public.profiles) as total_users,
          (select count(*) from public.profiles where status = 'pending') as pending_users,
          (select count(*) from public.operators where status = 'pending') as pending_operators,
          (select count(*) from public.vehicles where status = 'pending') as pending_vehicles,
          (select count(*) from public.bus_trips where status in ('scheduled','boarding','in_progress')) as active_trips,
          (select count(*) from public.bookings where status = 'confirmed') as confirmed_bookings,
          (select count(*) from public.payments where status = 'succeeded') as successful_payments,
          (select count(*) from public.ticket_scans where result = 'accepted') as accepted_scans
    """))
    pending = await session.execute(text("""
        select 'user' as kind, p.id::text as id, p.full_name as title,
               p.status::text as status, p.created_at
        from public.profiles p where p.status = 'pending'
        union all
        select 'operator', o.id::text, o.display_name, o.status::text, o.created_at
        from public.operators o where o.status = 'pending'
        union all
        select 'vehicle', v.id::text, v.plate_number, v.status::text, v.created_at
        from public.vehicles v where v.status = 'pending'
        order by created_at asc limit 30
    """))
    return {"metrics": dict(counts.mappings().one()), "pending_approvals": [dict(r) for r in pending.mappings().all()]}


@router.get("/users")
async def list_users(
    status: str | None = Query(default=None, pattern="^(pending|active|suspended|rejected)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select p.id, p.full_name, p.phone_e164, p.preferred_language,
               p.status::text as status, p.created_at,
               coalesce(array_agg(ur.role::text) filter (where ur.role is not null), '{}') as roles
        from public.profiles p left join public.user_roles ur on ur.user_id = p.id
        where (cast(:status as text) is null or p.status::text = cast(:status as text))
        group by p.id order by p.created_at desc limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/users/{user_id}/status")
async def change_user_status(
    user_id: UUID, change: StatusChange,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if change.status not in {"active", "suspended", "rejected"}:
        raise HTTPException(422, "User status must be active, suspended or rejected")
    if str(user_id) == admin["user_id"] and change.status != "active":
        raise HTTPException(400, "Administrators cannot suspend or reject their own account")
    result = await session.execute(text("""
        update public.profiles set status = cast(:status as public.account_status), updated_at = now()
        where id = :id and exists (select 1 from public.user_roles where user_id = :id and role = 'admin') is false
        returning id, full_name, status::text as status
    """), {"id": str(user_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None:
        raise HTTPException(404, "User not found or protected administrator account")
    await _audit(session, admin["user_id"], "user.status_changed", "profile", str(user_id), {"status": change.status, "reason": change.reason})
    await session.commit()
    return dict(row)


@router.patch("/operators/{operator_id}/status")
async def change_operator_status(
    operator_id: UUID, change: StatusChange,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if change.status not in {"active", "suspended", "rejected"}:
        raise HTTPException(422, "Operator status must be active, suspended or rejected")
    current_result = await session.execute(text("""
        select id::text as id, display_name, status::text as status
        from public.operators
        where id = :id
        for update
    """), {"id": str(operator_id)})
    current = current_result.mappings().one_or_none()
    if current is None:
        await session.rollback()
        raise HTTPException(404, "Operator not found")
    if current["status"] == change.status:
        await session.commit()
        return dict(current)

    if change.status != "active":
        active_result = await session.execute(text("""
            select count(*)::int
            from public.bus_trips t
            join public.vehicles v on v.id = t.vehicle_id
            where v.operator_id = :operator_id
              and t.status in ('scheduled', 'boarding', 'in_progress')
        """), {"operator_id": str(operator_id)})
        if int(active_result.scalar_one()):
            await session.rollback()
            raise HTTPException(
                409,
                "Operator has active trips. Complete or safely cancel those trips before suspending or rejecting the operator.",
            )

    result = await session.execute(text("""
        update public.operators set status = cast(:status as public.account_status)
        where id = :id returning id, display_name, status::text as status
    """), {"id": str(operator_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None:
        await session.rollback()
        raise HTTPException(404, "Operator not found")
    await _audit(session, admin["user_id"], "operator.status_changed", "operator", str(operator_id), {"status": change.status, "reason": change.reason})
    await session.commit()
    return dict(row)


@router.patch("/vehicles/{vehicle_id}/status")
async def change_vehicle_status(
    vehicle_id: UUID, change: StatusChange,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if change.status not in {"verified", "rejected", "inactive", "pending"}:
        raise HTTPException(422, "Invalid vehicle status")
    current_result = await session.execute(text("""
        select id::text as id, plate_number, status::text as status
        from public.vehicles where id = :id for update
    """), {"id": str(vehicle_id)})
    current = current_result.mappings().one_or_none()
    if current is None:
        await session.rollback()
        raise HTTPException(404, "Vehicle not found")
    if current["status"] == change.status:
        await session.commit()
        return dict(current)
    if change.status != "verified":
        active_result = await session.execute(text("""
            select count(*)::int
            from public.bus_trips
            where vehicle_id = :id and status in ('scheduled', 'boarding', 'in_progress')
        """), {"id": str(vehicle_id)})
        if int(active_result.scalar_one()):
            await session.rollback()
            raise HTTPException(409, "Vehicle is assigned to an active trip. Cancel or complete the trip before changing its status.")

    result = await session.execute(text("""
        update public.vehicles set status = cast(:status as public.vehicle_status)
        where id = :id returning id, plate_number, status::text as status
    """), {"id": str(vehicle_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None:
        await session.rollback()
        raise HTTPException(404, "Vehicle not found")
    await _audit(session, admin["user_id"], "vehicle.status_changed", "vehicle", str(vehicle_id), {"status": change.status, "reason": change.reason})
    await session.commit()
    return dict(row)


@router.patch("/trips/{trip_id}/status")
async def change_trip_status(
    trip_id: UUID, change: StatusChange,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    allowed = {"draft", "scheduled", "boarding", "in_progress", "completed", "cancelled"}
    if change.status not in allowed: raise HTTPException(422, "Invalid trip status")
    current_result = await session.execute(text("""
        select status::text as status
        from public.bus_trips
        where id = :id
        for update
    """), {"id": str(trip_id)})
    current = current_result.mappings().one_or_none()
    if current is None:
        await session.rollback()
        raise HTTPException(404, "Trip not found")

    current_status = current["status"]
    transitions = {
        "draft": {"scheduled", "cancelled"},
        "scheduled": {"boarding", "in_progress", "completed", "cancelled"},
        "boarding": {"in_progress", "completed", "cancelled"},
        "in_progress": {"completed", "cancelled"},
        "completed": set(),
        "cancelled": set(),
    }
    if change.status == current_status:
        await session.commit()
        return {"id": str(trip_id), "status": current_status}
    if change.status not in transitions.get(current_status, set()):
        await session.rollback()
        raise HTTPException(409, f"Invalid trip status transition: {current_status} to {change.status}.")

    if change.status == "cancelled":
        active_result = await session.execute(text("""
            select count(*)::int as active_count
            from public.bookings b
            where b.trip_id = :id
              and (
                b.status = 'confirmed'
                or (
                  b.status = 'pending'
                  and (
                    b.created_at >= now() - interval '10 minutes'
                    or exists (
                      select 1
                      from public.payments p
                      where p.booking_id = b.id
                        and (
                          p.status = 'succeeded'
                          or (
                            p.status in ('initiated', 'pending')
                            and (p.expires_at is null or p.expires_at > now())
                          )
                        )
                    )
                  )
                )
              )
        """), {"id": str(trip_id)})
        active_count = int(active_result.scalar_one())
        if active_count:
            await session.rollback()
            raise HTTPException(
                409,
                "Trip has active passenger bookings. Complete the passenger cancellation and payment-refund review workflow before cancelling it.",
            )

    result = await session.execute(text("""
        update public.bus_trips set status = cast(:status as public.trip_status)
        where id = :id returning id, status::text as status
    """), {"id": str(trip_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None:
        await session.rollback()
        raise HTTPException(404, "Trip not found")
    await _audit(session, admin["user_id"], "trip.status_changed", "bus_trip", str(trip_id), {"status": change.status, "reason": change.reason})
    await session.commit()
    return dict(row)


@router.get("/activity")
async def recent_activity(
    limit: int = Query(default=50, ge=1, le=100),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select id, actor_user_id, action, resource_type, resource_id, metadata, created_at
        from public.audit_logs order by created_at desc limit :limit
    """), {"limit": limit})
    return {"items": [dict(r) for r in result.mappings().all()]}


@router.get("/operators")
async def list_operators(
    status: str | None = Query(default=None, pattern="^(pending|active|suspended|rejected)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select o.id, o.display_name, o.legal_name, o.registration_number,
               o.status::text as status, o.created_at, p.full_name as owner_name,
               p.phone_e164 as owner_phone, count(v.id)::int as vehicle_count
        from public.operators o
        join public.profiles p on p.id = o.owner_user_id
        left join public.vehicles v on v.operator_id = o.id
        where (cast(:status as text) is null or o.status::text = cast(:status as text))
        group by o.id, p.id order by o.created_at desc limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/vehicles")
async def list_vehicles(
    status: str | None = Query(default=None, pattern="^(pending|verified|rejected|inactive)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select v.id, v.operator_id::text as operator_id, v.plate_number, v.vehicle_type, v.seat_capacity,
               v.status::text as status, v.created_at, o.display_name as operator_name,
               p.full_name as owner_name
        from public.vehicles v
        left join public.operators o on o.id = v.operator_id
        join public.profiles p on p.id = v.owner_user_id
        where (cast(:status as text) is null or v.status::text = cast(:status as text))
        order by v.created_at desc limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/trips")
async def list_trips(
    status: str | None = Query(default=None, pattern="^(draft|scheduled|boarding|in_progress|completed|cancelled)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select t.id, t.departure_at, t.arrival_estimate_at, t.fare_minor,
               t.currency, t.status::text as status, v.plate_number,
               o.display_name as operator_name, d.full_name as driver_name,
               os.name as origin_station, ds.name as destination_station,
               count(b.id) filter (where b.status = 'confirmed')::int as confirmed_passengers
        from public.bus_trips t
        join public.routes r on r.id = t.route_id
        join public.stations os on os.id = r.origin_station_id
        join public.stations ds on ds.id = r.destination_station_id
        join public.vehicles v on v.id = t.vehicle_id
        left join public.operators o on o.id = v.operator_id
        join public.profiles d on d.id = t.driver_user_id
        left join public.bookings b on b.trip_id = t.id
        where (cast(:status as text) is null or t.status::text = cast(:status as text))
        group by t.id, v.id, o.id, d.id, os.id, ds.id
        order by t.departure_at desc limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/routes")
async def list_routes(
    limit: int = Query(default=100, ge=1, le=200),
    offset: int = Query(default=0, ge=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select r.id, r.operator_id::text as operator_id, r.distance_km, r.active, r.created_at,
               os.name as origin_station, ds.name as destination_station,
               o.display_name as operator_name
        from public.routes r
        join public.stations os on os.id = r.origin_station_id
        join public.stations ds on ds.id = r.destination_station_id
        left join public.operators o on o.id = r.operator_id
        order by r.created_at desc limit :limit offset :offset
    """), {"limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/routes/{route_id}/active")
async def set_route_active(
    route_id: UUID,
    active: bool,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    current_result = await session.execute(text("""
        select id::text as id, active
        from public.routes where id = :id for update
    """), {"id": str(route_id)})
    current = current_result.mappings().one_or_none()
    if current is None:
        await session.rollback()
        raise HTTPException(404, "Route not found")
    if bool(current["active"]) == active:
        await session.commit()
        return dict(current)
    if not active:
        active_result = await session.execute(text("""
            select count(*)::int
            from public.bus_trips
            where route_id = :id and status in ('scheduled', 'boarding', 'in_progress')
        """), {"id": str(route_id)})
        if int(active_result.scalar_one()):
            await session.rollback()
            raise HTTPException(409, "Route has active trips. Cancel or complete those trips before deactivating the route.")

    result = await session.execute(text("""
        update public.routes set active = :active where id = :id
        returning id, active
    """), {"id": str(route_id), "active": active})
    row = result.mappings().one_or_none()
    if row is None:
        await session.rollback()
        raise HTTPException(404, "Route not found")
    await _audit(session, admin["user_id"], "route.active_changed", "route", str(route_id), {"active": active})
    await session.commit()
    return dict(row)


# Admin-managed reference data and fleet registration. All writes are audited.
class CityCreate(BaseModel):
    name: str = Field(min_length=2, max_length=120)
    region: str | None = Field(default=None, max_length=120)
    country_code: str = Field(default="ET", min_length=2, max_length=2, pattern="^[A-Z]{2}$")
    location_type: str = Field(default="unspecified", pattern="^(city|town|unspecified)$")


class StationCreate(BaseModel):
    city_id: int = Field(gt=0)
    name: str = Field(min_length=2, max_length=160)
    address: str | None = Field(default=None, max_length=300)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class OperatorCreate(BaseModel):
    owner_user_id: UUID
    legal_name: str = Field(min_length=2, max_length=200)
    display_name: str = Field(min_length=2, max_length=120)
    registration_number: str | None = Field(default=None, max_length=100)


class VehicleCreate(BaseModel):
    operator_id: UUID
    plate_number: str = Field(min_length=3, max_length=30)
    vehicle_type: str = Field(min_length=2, max_length=80)
    seat_capacity: int = Field(gt=0, le=100)


class RouteCreate(BaseModel):
    origin_station_id: UUID
    destination_station_id: UUID
    operator_id: UUID | None = None
    distance_km: float | None = Field(default=None, gt=0, le=10000)


@router.get("/cities")
async def list_cities(
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select id, name, region, country_code, location_type from public.cities
        order by name, region nulls first
    """))
    return {"items": [dict(r) for r in result.mappings().all()]}


@router.post("/cities/ethiopia-directory")
async def seed_ethiopia_city_directory(
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    # Insert the curated 126-city list in one statement. Re-running is safe.
    values_sql = []
    params: dict[str, Any] = {}
    for index, (name, region, _is_capital) in enumerate(ETHIOPIA_CITIES):
        values_sql.append(f"(:name_{index}, :region_{index}, 'ET')")
        params[f"name_{index}"] = name
        params[f"region_{index}"] = region
    result = await session.execute(text(
        "insert into public.cities (name, region, country_code) values "
        + ", ".join(values_sql)
        + " on conflict (name, region, country_code) do nothing returning id"
    ), params)
    inserted = len(result.fetchall())
    await _audit(session, admin["user_id"], "city.directory_seeded", "city_directory", "ET",
                 {"catalog_count": len(ETHIOPIA_CITIES), "inserted_count": inserted})
    await session.commit()
    return {"catalog_count": len(ETHIOPIA_CITIES), "inserted_count": inserted,
            "already_present_count": len(ETHIOPIA_CITIES) - inserted}


@router.patch("/cities/{city_id}")
async def update_city(
    city_id: int,
    city: CityCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    existing = await session.execute(
        text("select id from public.cities where id = :id"),
        {"id": city_id},
    )
    if existing.scalar_one_or_none() is None:
        raise HTTPException(404, "City not found")
    duplicate = await session.execute(text("""
        select id from public.cities
        where name = :name
          and region is not distinct from :region
          and country_code = :country_code
          and id <> :id
    """), {**city.model_dump(), "id": city_id})
    if duplicate.scalar_one_or_none() is not None:
        raise HTTPException(409, "Another city with this name and region already exists")
    result = await session.execute(text("""
        update public.cities
        set name = :name, region = :region, country_code = :country_code, location_type = :location_type
        where id = :id
        returning id, name, region, country_code, location_type
    """), {**city.model_dump(), "id": city_id})
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "city.updated", "city", str(city_id), city.model_dump())
    await session.commit()
    return dict(row)


@router.post("/cities", status_code=201)
async def create_city(
    city: CityCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    duplicate = await session.execute(text("""
        select id from public.cities
        where name = :name
          and region is not distinct from :region
          and country_code = :country_code
    """), city.model_dump())
    if duplicate.scalar_one_or_none() is not None:
        raise HTTPException(409, "This city and region already exist")
    result = await session.execute(text("""
        insert into public.cities (name, region, country_code, location_type)
        values (:name, :region, :country_code, :location_type)
        returning id, name, region, country_code, location_type
    """), city.model_dump())
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "city.created", "city", str(row["id"]), {})
    await session.commit()
    return dict(row)


@router.get("/stations")
async def list_stations(
    city_id: int | None = Query(default=None, gt=0),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select s.id, s.city_id, s.name, s.address, s.latitude, s.longitude,
               c.name as city_name, c.region
        from public.stations s join public.cities c on c.id = s.city_id
        where (cast(:city_id as bigint) is null or s.city_id = cast(:city_id as bigint))
        order by c.name, s.name
    """), {"city_id": city_id})
    return {"items": [dict(r) for r in result.mappings().all()]}


@router.post("/stations", status_code=201)
async def create_station(
    station: StationCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    city = await session.execute(text("select id from public.cities where id = :id"), {"id": station.city_id})
    if city.scalar_one_or_none() is None:
        raise HTTPException(404, "City not found")
    result = await session.execute(text("""
        insert into public.stations (city_id, name, address, latitude, longitude)
        values (:city_id, :name, :address, :latitude, :longitude)
        returning id, city_id, name, address, latitude, longitude
    """), station.model_dump())
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "station.created", "station", str(row["id"]), {"city_id": station.city_id})
    await session.commit()
    return dict(row)


@router.post("/operators", status_code=201)
async def create_operator(
    operator: OperatorCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    owner = await session.execute(text("""
        select p.id from public.profiles p
        join public.user_roles ur on ur.user_id = p.id and ur.role = 'operator'
        where p.id = :owner_id and p.status = 'active'
    """), {"owner_id": str(operator.owner_user_id)})
    if owner.scalar_one_or_none() is None:
        raise HTTPException(422, "Owner must be an active user with the operator role")
    result = await session.execute(text("""
        insert into public.operators (owner_user_id, legal_name, display_name, registration_number)
        values (:owner_user_id, :legal_name, :display_name, :registration_number)
        returning id, owner_user_id, legal_name, display_name, registration_number, status::text as status
    """), {**operator.model_dump(), "owner_user_id": str(operator.owner_user_id)})
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "operator.created", "operator", str(row["id"]), {})
    await session.commit()
    return dict(row)


@router.post("/vehicles", status_code=201)
async def create_vehicle(
    vehicle: VehicleCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    owner = await session.execute(text("""
        select owner_user_id from public.operators where id = :operator_id
    """), {"operator_id": str(vehicle.operator_id)})
    owner_id = owner.scalar_one_or_none()
    if owner_id is None:
        raise HTTPException(404, "Operator not found")
    result = await session.execute(text("""
        insert into public.vehicles
            (operator_id, owner_user_id, plate_number, vehicle_type, seat_capacity)
        values (:operator_id, :owner_user_id, :plate_number, :vehicle_type, :seat_capacity)
        returning id, operator_id, owner_user_id, plate_number, vehicle_type, seat_capacity, status::text as status
    """), {**vehicle.model_dump(), "operator_id": str(vehicle.operator_id), "owner_user_id": str(owner_id)})
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "vehicle.created", "vehicle", str(row["id"]), {})
    await session.commit()
    return dict(row)


@router.post("/routes", status_code=201)
async def create_route(
    route: RouteCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if route.origin_station_id == route.destination_station_id:
        raise HTTPException(422, "Origin and destination stations must differ")
    stations = await session.execute(text("""
        select count(*) from public.stations
        where id in (:origin_id, :destination_id)
    """), {"origin_id": str(route.origin_station_id), "destination_id": str(route.destination_station_id)})
    if stations.scalar_one() != 2:
        raise HTTPException(404, "Origin or destination station not found")
    if route.operator_id is not None:
        operator = await session.execute(text("select id from public.operators where id = :id"), {"id": str(route.operator_id)})
        if operator.scalar_one_or_none() is None:
            raise HTTPException(404, "Operator not found")
    result = await session.execute(text("""
        insert into public.routes (operator_id, origin_station_id, destination_station_id, distance_km)
        values (:operator_id, :origin_station_id, :destination_station_id, :distance_km)
        returning id, operator_id, origin_station_id, destination_station_id, distance_km, active
    """), {**route.model_dump(), "operator_id": str(route.operator_id) if route.operator_id else None,
           "origin_station_id": str(route.origin_station_id), "destination_station_id": str(route.destination_station_id)})
    row = result.mappings().one()
    await _audit(session, admin["user_id"], "route.created", "route", str(row["id"]), {})
    await session.commit()
    return dict(row)


# Trip scheduling requires verified reference records and an explicit seat map.
from datetime import datetime

class TripCreate(BaseModel):
    route_id: UUID
    vehicle_id: UUID
    driver_user_id: UUID
    departure_at: datetime
    arrival_estimate_at: datetime | None = None
    fare_minor: int = Field(ge=0)
    currency: str = Field(default="ETB", min_length=3, max_length=3, pattern="^[A-Z]{3}$")
    # Seat labels must be supplied from the vehicle's real seating plan.
    seat_codes: list[str] = Field(min_length=1, max_length=100)


@router.post("/trips", status_code=201)
async def create_trip(
    trip: TripCreate,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if trip.departure_at.tzinfo is None or trip.departure_at.utcoffset() is None:
        raise HTTPException(422, "Departure time must include a timezone")
    if trip.arrival_estimate_at is not None:
        if trip.arrival_estimate_at.tzinfo is None or trip.arrival_estimate_at.utcoffset() is None:
            raise HTTPException(422, "Arrival estimate must include a timezone")
        if trip.arrival_estimate_at <= trip.departure_at:
            raise HTTPException(422, "Arrival estimate must be after departure")
    cleaned_codes = [code.strip() for code in trip.seat_codes]
    if any(not code or len(code) > 20 for code in cleaned_codes):
        raise HTTPException(422, "Seat codes must be 1–20 characters")
    if len(set(cleaned_codes)) != len(cleaned_codes):
        raise HTTPException(422, "Seat codes must be unique")

    eligibility = await session.execute(text("""
        select r.id as route_id, r.operator_id as route_operator_id,
               v.id as vehicle_id, v.operator_id as vehicle_operator_id,
               v.seat_capacity, d.id as driver_user_id
        from public.routes r
        join public.vehicles v on v.id = :vehicle_id
        join public.operators op on op.id = v.operator_id
        join public.profiles d on d.id = :driver_user_id
        join public.user_roles ur on ur.user_id = d.id and ur.role = 'driver'
        where r.id = :route_id
          and r.active = true
          and v.status = 'verified'
          and op.status = 'active'
          and d.status = 'active'
          and (r.operator_id is null or r.operator_id = v.operator_id)
        for update of op, v, d, r
    """), {"route_id": str(trip.route_id), "vehicle_id": str(trip.vehicle_id),
           "driver_user_id": str(trip.driver_user_id)})
    eligible = eligibility.mappings().one_or_none()
    if eligible is None:
        raise HTTPException(422, "Trip requires an active route, verified vehicle assigned to its operator, and active driver-role user")
    if len(cleaned_codes) != eligible["seat_capacity"]:
        raise HTTPException(422, "Provide exactly one real seat code for every seat in the vehicle")

    result = await session.execute(text("""
        insert into public.bus_trips
            (route_id, vehicle_id, driver_user_id, departure_at, arrival_estimate_at, fare_minor, currency)
        values
            (:route_id, :vehicle_id, :driver_user_id, :departure_at, :arrival_estimate_at, :fare_minor, :currency)
        returning id, route_id, vehicle_id, driver_user_id, departure_at,
                  arrival_estimate_at, fare_minor, currency, status::text as status
    """), {"route_id": str(trip.route_id), "vehicle_id": str(trip.vehicle_id),
           "driver_user_id": str(trip.driver_user_id), "departure_at": trip.departure_at,
           "arrival_estimate_at": trip.arrival_estimate_at, "fare_minor": trip.fare_minor,
           "currency": trip.currency})
    row = result.mappings().one()
    for code in cleaned_codes:
        await session.execute(text("""
            insert into public.trip_seats (trip_id, seat_code) values (:trip_id, :seat_code)
        """), {"trip_id": str(row["id"]), "seat_code": code})
    await _audit(session, admin["user_id"], "trip.created", "bus_trip", str(row["id"]),
                 {"seat_count": len(cleaned_codes), "vehicle_id": str(trip.vehicle_id)})
    await session.commit()
    return {**dict(row), "seat_count": len(cleaned_codes)}

@router.get("/payment-reconciliation")
async def list_payment_reconciliation(
    limit: int = Query(default=50, ge=1, le=100),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """List payment callbacks requiring administrator reconciliation.

    This endpoint intentionally excludes webhook payloads, signatures, and
    provider credentials. It is administrator-only and read-only.
    """
    result = await session.execute(text("""
        select
          e.id::text as event_id,
          e.provider,
          e.provider_event_id,
          e.event_type,
          e.processing_status,
          e.received_at,
          e.processed_at,
          e.failure_code,
          p.id::text as payment_id,
          p.status::text as payment_status,
          p.amount_minor,
          p.currency,
          b.id::text as booking_id,
          coalesce(b.status::text, 'missing') as booking_status
        from public.payment_webhook_events e
        left join public.payments p
          on p.provider = e.provider
         and p.provider_reference = e.provider_reference
        left join public.bookings b on b.id = p.booking_id
        where e.failure_code in (
            'payment_succeeded_booking_not_confirmed',
            'late_success_refund_review_required'
        )
        or (
            p.status::text = 'succeeded'
            and coalesce(b.status::text, 'missing') <> 'confirmed'
        )
        order by e.received_at desc
        limit :limit
    """), {"limit": limit})
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit}

@router.get("/refund-reconciliation")
async def list_refund_reconciliation(
    status: str | None = Query(default=None, pattern="^(requested|approved|rejected|completed)$"),
    limit: int = Query(default=50, ge=1, le=100),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Admin-only queue for passenger cancellation and manual refund review."""
    query = """
        select
          r.id::text as request_id,
          r.booking_id::text as booking_id,
          r.payment_id::text as payment_id,
          r.passenger_user_id::text as passenger_user_id,
          p.full_name as passenger_name,
          r.reason,
          r.status,
          r.refund_amount_minor,
          r.currency,
          r.admin_note,
          r.refund_reference,
          r.requested_at,
          r.reviewed_at,
          r.completed_at,
          pay.provider,
          pay.status::text as payment_status,
          b.status::text as booking_status
        from public.booking_cancellation_requests r
        join public.payments pay on pay.id = r.payment_id
        join public.bookings b on b.id = r.booking_id
        left join public.profiles p on p.id = r.passenger_user_id
    """
    params: dict[str, Any] = {"limit": limit}
    if status is not None:
        # Avoid an untyped NULL parameter in asyncpg's prepared statement.
        query += "\nwhere r.status = :status"
        params["status"] = status
    query += """
        order by
          case r.status when 'requested' then 0 when 'approved' then 1 else 2 end,
          r.requested_at asc
        limit :limit
    """
    result = await session.execute(text(query), params)
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit}


@router.patch("/refund-reconciliation/{request_id}")
async def review_refund_reconciliation(
    request_id: UUID,
    action: RefundReviewAction,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Approve/reject a request, or record a manually executed refund."""
    if action.action == "complete" and not action.refund_reference:
        raise HTTPException(422, "A verified refund transaction/reference is required to complete a refund")
    try:
        result = await session.execute(text("""
            select r.id::text as request_id, r.booking_id::text as booking_id,
                   r.payment_id::text as payment_id, r.passenger_user_id::text as passenger_user_id,
                   r.status as request_status, r.refund_amount_minor, r.currency
            from public.booking_cancellation_requests r
            where r.id = :request_id
            for update of r
        """), {"request_id": str(request_id)})
        row = result.mappings().first()
        if not row:
            raise HTTPException(404, "Refund review request not found")

        if action.action in {"approve", "reject"}:
            if row["request_status"] != "requested":
                raise HTTPException(409, "Only requested items can be approved or rejected")
            new_status = "approved" if action.action == "approve" else "rejected"
            await session.execute(text("""
                update public.booking_cancellation_requests
                set status = :status, admin_note = :admin_note,
                    reviewed_at = now(), reviewed_by = :admin_id
                where id = :request_id
            """), {
                "status": new_status,
                "admin_note": action.admin_note,
                "admin_id": str(admin["user_id"]),
                "request_id": str(request_id),
            })
        else:
            if row["request_status"] != "approved":
                raise HTTPException(409, "Only approved requests can be marked refunded")
            # Match the global lock order: tickets -> booking -> payment.
            # Passenger cancellation requests lock booking before payment, and
            # ticket scans lock ticket before booking.
            # Lock tickets before the booking, matching the ticket-scan lock order.
            # This prevents a scan/refund deadlock and closes the boarding race.
            await session.execute(text("""
                select id from public.tickets
                where booking_id = :booking_id
                for update
            """), {"booking_id": row["booking_id"]})
            booking_lock = await session.execute(text("""
                select status::text as status
                from public.bookings
                where id = :booking_id
                for update
            """), {"booking_id": row["booking_id"]})
            locked_booking = booking_lock.mappings().first()
            if not locked_booking or locked_booking["status"] != "confirmed":
                raise HTTPException(409, "Booking is not in a refundable confirmed state")
            payment_lock = await session.execute(text("""
                select status::text as status
                from public.payments
                where id = :payment_id
                for update
            """), {"payment_id": row["payment_id"]})
            locked_payment = payment_lock.mappings().first()
            if not locked_payment or locked_payment["status"] != "succeeded":
                raise HTTPException(409, "Only successful payments can be marked refunded")
            scanned_result = await session.execute(text("""
                select exists (
                    select 1
                    from public.tickets t
                    join public.ticket_scans s on s.ticket_id = t.id
                    where t.booking_id = :booking_id and s.result = 'accepted'
                )
            """), {"booking_id": row["booking_id"]})
            if scanned_result.scalar():
                raise HTTPException(409, "This ticket has already been accepted for boarding; refund completion is blocked")
            payment_update = await session.execute(text("""
                update public.payments
                set status = 'refunded', updated_at = now()
                where id = :payment_id and status::text = 'succeeded'
                returning id
            """), {"payment_id": row["payment_id"]})
            if payment_update.first() is None:
                raise HTTPException(409, "Payment changed during refund completion")
            booking_update = await session.execute(text("""
                update public.bookings
                set status = 'refunded', updated_at = now()
                where id = :booking_id and status::text = 'confirmed'
                returning id
            """), {"booking_id": row["booking_id"]})
            if booking_update.first() is None:
                raise HTTPException(409, "Booking changed during refund completion")
            await session.execute(text("""
                update public.tickets
                set revoked_at = coalesce(revoked_at, now())
                where booking_id = :booking_id and revoked_at is null
            """), {"booking_id": row["booking_id"]})
            await session.execute(text("""
                update public.booking_cancellation_requests
                set status = 'completed', admin_note = :admin_note,
                    refund_reference = :refund_reference,
                    reviewed_at = coalesce(reviewed_at, now()),
                    reviewed_by = :admin_id,
                    completed_at = now()
                where id = :request_id
            """), {
                "admin_note": action.admin_note,
                "refund_reference": action.refund_reference,
                "admin_id": str(admin["user_id"]),
                "request_id": str(request_id),
            })

        await _audit(
            session, admin["user_id"], f"booking.refund_{action.action}",
            "booking_cancellation_request", str(request_id),
            {"booking_id": row["booking_id"], "payment_id": row["payment_id"],
             "refund_amount_minor": int(row["refund_amount_minor"]), "currency": row["currency"],
             "refund_reference": action.refund_reference if action.action == "complete" else None},
        )
        await create_notification(
            session,
            user_id=row["passenger_user_id"],
            notification_type=f"booking.refund_{action.action}",
            title={
                "approve": "Cancellation approved",
                "reject": "Cancellation request declined",
                "complete": "Refund recorded",
            }[action.action],
            body={
                "approve": "Your cancellation request was approved and is awaiting refund processing.",
                "reject": "Your cancellation request was declined. Contact support if you need clarification.",
                "complete": "Your refund has been recorded by the administrator.",
            }[action.action],
            data={"booking_id": row["booking_id"], "request_id": str(request_id)},
        )
        await session.commit()
        await dispatch_push(
            session,
            row["passenger_user_id"],
            {
                "approve": "Cancellation approved",
                "reject": "Cancellation request declined",
                "complete": "Refund recorded",
            }[action.action],
            {
                "approve": "Your cancellation request was approved and is awaiting refund processing.",
                "reject": "Your cancellation request was declined. Contact support if you need clarification.",
                "complete": "Your refund has been recorded by the administrator.",
            }[action.action],
            {"type": f"booking.refund_{action.action}", "booking_id": row["booking_id"], "request_id": str(request_id)},
        )
        return {
            "request_id": str(request_id),
            "booking_id": row["booking_id"],
            "status": {"approve": "approved", "reject": "rejected", "complete": "completed"}[action.action],
            "refund_reference": action.refund_reference if action.action == "complete" else None,
        }
    except HTTPException:
        await session.rollback()
        raise
    except IntegrityError as exc:
        await session.rollback()
        raise HTTPException(409, "Refund reference is already recorded or the request conflicts with another update") from exc
    except Exception as exc:
        await session.rollback()
        raise HTTPException(503, "Refund review service is temporarily unavailable") from exc

