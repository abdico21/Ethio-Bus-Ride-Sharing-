from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session

router = APIRouter()


class StatusChange(BaseModel):
    status: str = Field(min_length=3, max_length=20)
    reason: str | None = Field(default=None, max_length=500)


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
    result = await session.execute(text("""
        update public.operators set status = cast(:status as public.account_status)
        where id = :id returning id, display_name, status::text as status
    """), {"id": str(operator_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None: raise HTTPException(404, "Operator not found")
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
    result = await session.execute(text("""
        update public.vehicles set status = cast(:status as public.vehicle_status)
        where id = :id returning id, plate_number, status::text as status
    """), {"id": str(vehicle_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None: raise HTTPException(404, "Vehicle not found")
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
    result = await session.execute(text("""
        update public.bus_trips set status = cast(:status as public.trip_status)
        where id = :id returning id, status::text as status
    """), {"id": str(trip_id), "status": change.status})
    row = result.mappings().one_or_none()
    if row is None: raise HTTPException(404, "Trip not found")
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
        select v.id, v.plate_number, v.vehicle_type, v.seat_capacity,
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
        select r.id, r.distance_km, r.active, r.created_at,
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
    result = await session.execute(text("""
        update public.routes set active = :active where id = :id
        returning id, active
    """), {"id": str(route_id), "active": active})
    row = result.mappings().one_or_none()
    if row is None:
        raise HTTPException(404, "Route not found")
    await _audit(session, admin["user_id"], "route.active_changed", "route", str(route_id), {"active": active})
    await session.commit()
    return dict(row)
