from datetime import datetime
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_current_user
from app.core.db import get_session

router = APIRouter()


class DeviceRegistration(BaseModel):
    token: str = Field(min_length=20, max_length=4096)
    platform: Literal["android", "ios", "web"] = "android"
    device_label: str | None = Field(default=None, max_length=120)


@router.post("/devices", status_code=201)
async def register_device(
    payload: DeviceRegistration,
    user: dict = Depends(require_current_user),
    session: AsyncSession = Depends(get_session),
):
    try:
        result = await session.execute(text("""
            insert into public.notification_devices (user_id, fcm_token, platform, device_label)
            values (:user_id, :token, :platform, :label)
            on conflict (fcm_token) do update
              set platform = excluded.platform,
                  device_label = excluded.device_label, last_seen_at = now()
              where public.notification_devices.user_id = excluded.user_id
            returning id::text as id, platform, last_seen_at
        """), {"user_id": user["user_id"], "token": payload.token,
               "platform": payload.platform, "label": payload.device_label})
        row = result.mappings().first()
        if row is None:
            await session.rollback()
            raise HTTPException(status_code=409, detail="This device token is already registered to another account")
        await session.commit()
        return dict(row)
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Device registration is temporarily unavailable") from exc


@router.delete("/devices")
async def unregister_device(
    token: str = Query(min_length=20, max_length=4096),
    user: dict = Depends(require_current_user),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(text("""
        delete from public.notification_devices
        where user_id = :user_id and fcm_token = :token
        returning id
    """), {"user_id": user["user_id"], "token": token})
    deleted = result.first() is not None
    await session.commit()
    return {"deleted": deleted}


@router.get("")
async def list_notifications(
    user: dict = Depends(require_current_user),
    session: AsyncSession = Depends(get_session),
    unread_only: bool = False,
    limit: int = Query(default=30, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
):
    result = await session.execute(text("""
        select id::text as id, notification_type, title, body, data, read_at, created_at
        from public.notifications
        where user_id = :user_id and (not :unread_only or read_at is null)
        order by created_at desc limit :limit offset :offset
    """), {"user_id": user["user_id"], "unread_only": unread_only,
           "limit": limit, "offset": offset})
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/{notification_id}/read")
async def mark_notification_read(
    notification_id: UUID,
    user: dict = Depends(require_current_user),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(text("""
        update public.notifications set read_at = coalesce(read_at, now())
        where id = :id and user_id = :user_id
        returning id::text as id, read_at
    """), {"id": str(notification_id), "user_id": user["user_id"]})
    row = result.mappings().first()
    if not row:
        await session.rollback()
        raise HTTPException(status_code=404, detail="Notification not found")
    await session.commit()
    return dict(row)
