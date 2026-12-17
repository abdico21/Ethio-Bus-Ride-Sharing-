from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session

router = APIRouter()


def validate_request_transition(current: str, requested: str) -> None:
    allowed = {
        "requested": {"assigned", "cancelled"},
        "assigned": {"in_progress", "cancelled"},
        "in_progress": {"completed", "cancelled"},
    }
    if requested not in allowed.get(current, set()):
        raise HTTPException(status_code=409, detail="Assistance request status transition is not allowed")


class AssistanceRequestCreate(BaseModel):
    trip_id: UUID | None = None
    request_note: str = Field(min_length=3, max_length=1000)
    consent_to_staff_contact: bool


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
          (passenger_user_id, trip_id, request_note, consented_at)
        values (:passenger, :trip_id, :note, now())
        returning id::text as id, trip_id::text as trip_id, request_note,
                  status, created_at, updated_at
    """), {"passenger": user["user_id"], "trip_id": str(payload.trip_id) if payload.trip_id else None,
           "note": payload.request_note.strip()})
    request = dict(result.mappings().one())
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
               status, created_at, updated_at
        from public.call_center_requests
        where passenger_user_id = :passenger
        order by created_at desc limit :limit
    """), {"passenger": user["user_id"], "limit": limit})
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.get("/requests")
async def list_call_center_queue(
    user: dict = Depends(require_roles("admin", "operator")),
    session: AsyncSession = Depends(get_session),
    status: str | None = Query(default=None, pattern=r"^(requested|assigned|in_progress|completed|cancelled)$"),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    await _require_call_center_staff(session, user["user_id"])
    result = await session.execute(text("""
        select r.id::text as id, r.passenger_user_id::text as passenger_user_id,
               p.full_name as passenger_name, p.phone_e164, r.trip_id::text as trip_id,
               r.request_note, r.status, r.assigned_to::text as assigned_to,
               r.staff_note, r.created_at, r.updated_at
        from public.call_center_requests r
        join public.profiles p on p.id = r.passenger_user_id
        where (:status is null or r.status = :status)
        order by case r.status when 'requested' then 0 when 'assigned' then 1
                 when 'in_progress' then 2 else 3 end, r.created_at asc
        limit :limit offset :offset
    """), {"status": status, "limit": limit, "offset": offset})
    return {"items": [dict(row) for row in result.mappings().all()],
            "limit": limit, "offset": offset}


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
        select id from public.profiles where id = :user_id and status = 'active'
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
