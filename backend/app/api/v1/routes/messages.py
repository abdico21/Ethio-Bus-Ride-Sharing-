from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push

router = APIRouter()


class MessageCreate(BaseModel):
    body: str = Field(min_length=1, max_length=2000)


def _participant_query():
    return text("""
        select b.id::text as booking_id, b.passenger_user_id::text as passenger_user_id,
               t.driver_user_id::text as driver_user_id,
               b.status::text as booking_status, t.status::text as trip_status
        from public.bookings b
        join public.bus_trips t on t.id = b.trip_id
        where b.id = :booking_id
          and b.status in ('confirmed', 'completed')
          and t.status <> 'cancelled'
          and (b.passenger_user_id = :user_id or t.driver_user_id = :user_id)
    """)


async def _get_thread(session: AsyncSession, booking_id: UUID, user: dict):
    result = await session.execute(
        _participant_query(),
        {"booking_id": str(booking_id), "user_id": user["user_id"]},
    )
    row = result.mappings().first()
    if row is None:
        # Do not reveal whether another user's booking exists.
        raise HTTPException(status_code=404, detail="Message conversation not found")
    return dict(row)


@router.get("/bookings/{booking_id}")
async def list_booking_messages(
    booking_id: UUID,
    user: dict = Depends(require_roles("passenger", "driver")),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=50, ge=1, le=100),
    before_id: UUID | None = None,
):
    await _get_thread(session, booking_id, user)
    try:
        await session.execute(text("""
            update public.booking_messages
            set read_at = coalesce(read_at, now())
            where booking_id = :booking_id and sender_user_id <> :user_id
        """), {"booking_id": str(booking_id), "user_id": user["user_id"]})
        result = await session.execute(text("""
            select m.id::text as id, m.sender_user_id::text as sender_user_id,
                   m.body, m.created_at, m.read_at,
                   p.full_name as sender_name
            from public.booking_messages m
            join public.profiles p on p.id = m.sender_user_id
            where m.booking_id = :booking_id
              and (cast(:before_id as uuid) is null or m.created_at < (
                  select created_at from public.booking_messages where id = :before_id and booking_id = :booking_id
              ))
            order by m.created_at desc
            limit :limit
        """), {"booking_id": str(booking_id), "before_id": str(before_id) if before_id else None, "limit": limit})
        await session.commit()
        items = [dict(row) for row in result.mappings().all()]
        items.reverse()
        return {"items": items, "limit": limit}
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Messages are temporarily unavailable") from exc


@router.post("/bookings/{booking_id}", status_code=201)
async def send_booking_message(
    booking_id: UUID,
    payload: MessageCreate,
    user: dict = Depends(require_roles("passenger", "driver")),
    session: AsyncSession = Depends(get_session),
):
    thread = await _get_thread(session, booking_id, user)
    if thread["booking_status"] != "confirmed" or thread["trip_status"] not in {"scheduled", "boarding", "in_progress"}:
        raise HTTPException(status_code=409, detail="Messaging is available only for active confirmed trips")
    body = payload.body.strip()
    if not body:
        raise HTTPException(status_code=422, detail="Message cannot be blank")
    recipient_id = (thread["driver_user_id"] if user["user_id"] == thread["passenger_user_id"]
                    else thread["passenger_user_id"])
    try:
        rate = await session.execute(text("""
            select count(*) from public.booking_messages
            where sender_user_id = :user_id and created_at > now() - interval '1 minute'
        """), {"user_id": user["user_id"]})
        if rate.scalar_one() >= 20:
            raise HTTPException(status_code=429, detail="Message rate limit reached; try again shortly")
        result = await session.execute(text("""
            insert into public.booking_messages (booking_id, sender_user_id, body)
            values (:booking_id, :sender_id, :body)
            returning id::text as id, sender_user_id::text as sender_user_id,
                      body, created_at, read_at
        """), {"booking_id": str(booking_id), "sender_id": user["user_id"], "body": body})
        message = dict(result.mappings().one())
        await create_notification(
            session, user_id=recipient_id, notification_type="message.new",
            title="New trip message", body="You have a new message about your bus trip.",
            data={"booking_id": str(booking_id), "message_id": message["id"]},
        )
        await session.commit()
        await dispatch_push(
            session, recipient_id, "New trip message", "You have a new message about your bus trip.",
            {"type": "message.new", "booking_id": str(booking_id)},
        )
        return message
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Message could not be sent") from exc
