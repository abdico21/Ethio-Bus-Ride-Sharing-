from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_operator_owner, require_roles
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push

router = APIRouter()


class IncidentCreate(BaseModel):
    trip_id: UUID
    category: str = Field(pattern=r"^(medical|accident|safety|vehicle_breakdown|road_hazard|other)$")
    severity: str = Field(default="high", pattern=r"^(low|medium|high|critical)$")
    description: str = Field(min_length=5, max_length=2000)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class IncidentStatusChange(BaseModel):
    status: str = Field(pattern=r"^(acknowledged|resolved)$")
    resolution_note: str | None = Field(default=None, max_length=1000)


def validate_incident_transition(current_status: str, requested_status: str) -> None:
    """Enforce a one-way incident workflow and reject duplicate transitions."""
    allowed = {
        "open": {"acknowledged", "resolved"},
        "acknowledged": {"resolved"},
        "resolved": set(),
    }
    if requested_status not in allowed.get(current_status, set()):
        raise HTTPException(status_code=409, detail="Incident status transition is not allowed")


@router.post("", status_code=201)
async def report_incident(
    payload: IncidentCreate,
    user: dict = Depends(require_roles("passenger", "driver")),
    session: AsyncSession = Depends(get_session),
):
    if (payload.latitude is None) != (payload.longitude is None):
        raise HTTPException(422, "Latitude and longitude must be provided together")
    participant = await session.execute(text("""
        select t.id::text as trip_id, t.driver_user_id::text as driver_user_id,
               exists(select 1 from public.bookings b where b.trip_id = t.id
                      and b.passenger_user_id = :user_id and b.status in ('confirmed','completed')) as is_passenger
        from public.bus_trips t where t.id = :trip_id
          and (t.driver_user_id = :user_id or exists (
            select 1 from public.bookings b where b.trip_id = t.id
              and b.passenger_user_id = :user_id and b.status in ('confirmed','completed')))
    """), {"trip_id": str(payload.trip_id), "user_id": user["user_id"]})
    trip = participant.mappings().first()
    if not trip:
        raise HTTPException(404, "Trip not found or user is not a trip participant")
    result = await session.execute(text("""
        insert into public.trip_incidents
          (trip_id, reporter_user_id, category, severity, description, latitude, longitude)
        values (:trip_id, :reporter, :category, :severity, :description, :latitude, :longitude)
        returning id::text as id, trip_id::text as trip_id, category, severity, description,
                  latitude, longitude, status, created_at
    """), {"trip_id": str(payload.trip_id), "reporter": user["user_id"],
           "category": payload.category, "severity": payload.severity,
           "description": payload.description.strip(), "latitude": payload.latitude,
           "longitude": payload.longitude})
    incident = dict(result.mappings().one())
    admins = await session.execute(text("""
        select ur.user_id::text from public.user_roles ur
        join public.profiles p on p.id = ur.user_id
        where ur.role = 'admin' and p.status = 'active'
    """))
    recipients = [r[0] for r in admins.all()]
    operator_owner = await session.execute(text("""
        select distinct op.owner_user_id::text
        from public.bus_trips t
        join public.vehicles v on v.id = t.vehicle_id
        join public.operators op on op.id = v.operator_id
        join public.profiles owner_profile on owner_profile.id = op.owner_user_id
        where t.id = :trip_id and owner_profile.status = 'active'
    """), {"trip_id": str(payload.trip_id)})
    recipients.extend(r[0] for r in operator_owner.all())
    if trip["driver_user_id"] != user["user_id"]:
        recipients.append(trip["driver_user_id"])
    recipients = list(dict.fromkeys(recipients))
    for recipient in recipients:
        await create_notification(
            session, user_id=recipient, notification_type="incident.reported",
            title="Trip safety incident reported",
            body=f"A {payload.severity} severity {payload.category.replace('_', ' ')} incident needs attention.",
            data={"incident_id": incident["id"], "trip_id": incident["trip_id"]},
        )
    await session.commit()
    for recipient in recipients:
        await dispatch_push(session, recipient, "Trip safety incident reported",
                            "A trip incident needs attention.",
                            {"type": "incident.reported", "incident_id": incident["id"]})
    return incident


@router.get("/mine")
async def my_incidents(
    user: dict = Depends(require_roles("passenger", "driver")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=30, ge=1, le=100),
):
    result = await session.execute(text("""
        select id::text as id, trip_id::text as trip_id, category, severity, description,
               latitude, longitude, status, resolution_note, created_at, updated_at
        from public.trip_incidents where reporter_user_id = :user_id
        order by created_at desc limit :limit
    """), {"user_id": user["user_id"], "limit": limit})
    return {"items": [dict(r) for r in result.mappings().all()]}


@router.get("")
async def list_incidents(
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
    status: str | None = Query(default=None, pattern=r"^(open|acknowledged|resolved)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    result = await session.execute(text("""
        select i.id::text as id, i.trip_id::text as trip_id,
               i.reporter_user_id::text as reporter_user_id, p.full_name as reporter_name,
               i.category, i.severity, i.description, i.latitude, i.longitude,
               i.status, i.resolution_note, i.created_at, i.updated_at
        from public.trip_incidents i join public.profiles p on p.id = i.reporter_user_id
        where (cast(:status as text) is null or i.status::text = cast(:status as text))
        order by case i.severity when 'critical' then 0 when 'high' then 1 when 'medium' then 2 else 3 end,
                 i.created_at desc limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(r) for r in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/{incident_id}/status")
async def update_incident_status(
    incident_id: UUID,
    change: IncidentStatusChange,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
):
    if change.status == "resolved" and not (change.resolution_note or "").strip():
        raise HTTPException(422, "A resolution note is required")
    context = await session.execute(text("""
        select i.reporter_user_id::text as reporter_user_id, i.trip_id::text as trip_id,
               i.status::text as current_status, op.owner_user_id::text as operator_user_id
        from public.trip_incidents i
        join public.bus_trips t on t.id = i.trip_id
        left join public.vehicles v on v.id = t.vehicle_id
        left join public.operators op on op.id = v.operator_id
        where i.id = :id
        for update of i
    """), {"id": str(incident_id)})
    incident_context = context.mappings().first()
    if not incident_context:
        raise HTTPException(404, "Incident not found")
    validate_incident_transition(incident_context["current_status"], change.status)
    result = await session.execute(text("""
        update public.trip_incidents
        set status = :status,
            acknowledged_by = case when :status = 'acknowledged' then :admin_id else acknowledged_by end,
            resolved_by = case when :status = 'resolved' then :admin_id else resolved_by end,
            resolution_note = case when :status = 'resolved' then :note else resolution_note end,
            updated_at = now()
        where id = :id and status <> 'resolved'
        returning id::text as id, status, resolution_note, updated_at
    """), {"status": change.status, "admin_id": admin["user_id"],
           "note": change.resolution_note.strip() if change.resolution_note else None,
           "id": str(incident_id)})
    row = result.mappings().first()
    if not row:
        await session.rollback()
        raise HTTPException(409, "Incident is already resolved or has changed")
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, 'incident.status_changed', 'trip_incident', :incident_id,
                jsonb_build_object('status', :status, 'resolution_note', :note))
    """), {"actor": admin["user_id"], "incident_id": str(incident_id),
           "status": change.status, "note": change.resolution_note})
    recipients = {incident_context["reporter_user_id"], incident_context["operator_user_id"]}
    recipients.discard(None)
    title = "Safety incident resolved" if change.status == "resolved" else "Safety incident acknowledged"
    body = ("The safety team has resolved your reported incident." if change.status == "resolved"
            else "The safety team has acknowledged the reported incident.")
    for recipient in recipients:
        await create_notification(session, user_id=recipient,
            notification_type=f"incident.{change.status}", title=title, body=body,
            data={"incident_id": str(incident_id), "trip_id": incident_context["trip_id"]})
    await session.commit()
    for recipient in recipients:
        await dispatch_push(session, recipient, title, body,
            {"type": f"incident.{change.status}", "incident_id": str(incident_id)})
    return dict(row)


@router.patch("/{incident_id}/acknowledge")
async def operator_acknowledge_incident(
    incident_id: UUID,
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
):
    """Allow only the owning operator to acknowledge an incident for its fleet."""
    result = await session.execute(text("""
        update public.trip_incidents i
        set status = 'acknowledged', acknowledged_by = :user_id, updated_at = now()
        from public.bus_trips t
        join public.vehicles v on v.id = t.vehicle_id
        join public.operators op on op.id = v.operator_id
        where i.id = :incident_id and i.trip_id = t.id
          and op.owner_user_id = :user_id and i.status = 'open'
        returning i.id::text as id, i.trip_id::text as trip_id,
                  i.reporter_user_id::text as reporter_user_id, i.status, i.updated_at
    """), {"incident_id": str(incident_id), "user_id": user["user_id"]})
    row = result.mappings().first()
    if not row:
        await session.rollback()
        raise HTTPException(404, "Open incident not found for your fleet")
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, 'incident.operator_acknowledged', 'trip_incident', :incident_id,
                jsonb_build_object('status', 'acknowledged'))
    """), {"actor": user["user_id"], "incident_id": str(incident_id)})
    await create_notification(session, user_id=row["reporter_user_id"],
        notification_type="incident.acknowledged", title="Operator acknowledged your incident",
        body="The bus operator has received your safety report.",
        data={"incident_id": str(incident_id), "trip_id": row["trip_id"]})
    await session.commit()
    await dispatch_push(session, row["reporter_user_id"], "Operator acknowledged your incident",
        "The bus operator has received your safety report.",
        {"type": "incident.acknowledged", "incident_id": str(incident_id)})
    return {"id": row["id"], "trip_id": row["trip_id"], "status": row["status"], "updated_at": row["updated_at"]}


@router.get("/operator")
async def operator_incidents(
    user: dict = Depends(require_operator_owner),
    session: AsyncSession = Depends(get_session),
    status: str | None = Query(default=None, pattern=r"^(open|acknowledged|resolved)$"),
    limit: int = Query(default=50, ge=1, le=100),
):
    """Return incidents only for trips operated by this user's organizations."""
    result = await session.execute(text("""
        select i.id::text as id, i.trip_id::text as trip_id,
               i.reporter_user_id::text as reporter_user_id, p.full_name as reporter_name,
               i.category, i.severity, i.description, i.latitude, i.longitude,
               i.status, i.created_at, i.updated_at,
               origin_city.name as origin_city, destination_city.name as destination_city,
               v.plate_number
        from public.trip_incidents i
        join public.bus_trips t on t.id = i.trip_id
        join public.vehicles v on v.id = t.vehicle_id
        join public.operators op on op.id = v.operator_id
        join public.profiles p on p.id = i.reporter_user_id
        join public.routes r on r.id = t.route_id
        join public.stations os on os.id = r.origin_station_id
        join public.cities origin_city on origin_city.id = os.city_id
        join public.stations ds on ds.id = r.destination_station_id
        join public.cities destination_city on destination_city.id = ds.city_id
        where op.owner_user_id = :user_id
          and (cast(:status as text) is null or i.status::text = cast(:status as text))
        order by case i.severity when 'critical' then 0 when 'high' then 1
                 when 'medium' then 2 else 3 end, i.created_at desc
        limit :limit
    """), {"user_id": user["user_id"], "status": status, "limit": limit})
    return {"items": [dict(r) for r in result.mappings().all()]}
