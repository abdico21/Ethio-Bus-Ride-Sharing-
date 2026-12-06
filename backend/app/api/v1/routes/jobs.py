import hmac

from fastapi import APIRouter, Depends, Header, HTTPException
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.db import get_session
from app.notifications.service import create_notification, dispatch_push

router = APIRouter()


@router.post("/trip-reminders/dispatch")
async def dispatch_due_trip_reminders(
    x_job_secret: str | None = Header(default=None),
    session: AsyncSession = Depends(get_session),
):
    """Internal scheduled-job endpoint. A shared secret is mandatory; never expose it in apps."""
    expected = settings.reminder_job_secret
    if not expected or not x_job_secret or not hmac.compare_digest(expected, x_job_secret):
        raise HTTPException(401, "Invalid job credentials")

    result = await session.execute(text("""
        select r.id::text as reminder_id, r.passenger_user_id::text as user_id,
               r.booking_id::text as booking_id, r.trip_id::text as trip_id,
               r.reminder_kind, t.departure_at
        from public.trip_reminders r
        join public.bookings b on b.id = r.booking_id
        join public.bus_trips t on t.id = r.trip_id
        where r.sent_at is null and r.scheduled_for <= now()
          and b.status = 'confirmed' and t.status in ('scheduled','boarding')
        order by r.scheduled_for
        limit 100 for update of r skip locked
    """))
    reminders = [dict(r) for r in result.mappings().all()]
    push_jobs = []
    for reminder in reminders:
        kind = reminder["reminder_kind"]
        title = "Your bus trip is tomorrow" if kind == "24_hours" else "Your bus trip is approaching"
        body = "Please review your booking and plan to arrive at the station early."
        await create_notification(
            session, user_id=reminder["user_id"], notification_type="trip.reminder",
            title=title, body=body,
            data={"booking_id": reminder["booking_id"], "trip_id": reminder["trip_id"],
                  "reminder_kind": kind, "departure_at": reminder["departure_at"].isoformat()},
        )
        await session.execute(text("update public.trip_reminders set sent_at = now() where id = :id"),
                              {"id": reminder["reminder_id"]})
        push_jobs.append((reminder["user_id"], title, body, reminder["trip_id"]))
    await session.commit()
    for user_id, title, body, trip_id in push_jobs:
        await dispatch_push(session, user_id, title, body,
                            {"type": "trip.reminder", "trip_id": trip_id})
    return {"processed": len(reminders)}
