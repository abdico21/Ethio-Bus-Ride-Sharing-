from __future__ import annotations

import asyncio
import json
import logging
from functools import lru_cache
from typing import Any

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings

logger = logging.getLogger(__name__)


@lru_cache(maxsize=1)
def _firebase_app():
    """Initialize Firebase Admin only when a service-account JSON is configured."""
    if not settings.firebase_service_account_json:
        return None
    try:
        import firebase_admin
        from firebase_admin import credentials

        try:
            return firebase_admin.get_app()
        except ValueError:
            service_account = json.loads(settings.firebase_service_account_json)
            return firebase_admin.initialize_app(credentials.Certificate(service_account))
    except Exception:
        logger.exception("Firebase Admin initialization failed")
        return None


def _send_fcm(tokens: list[str], title: str, body: str, data: dict[str, Any]) -> None:
    app = _firebase_app()
    if app is None or not tokens:
        return
    from firebase_admin import messaging

    message = messaging.MulticastMessage(
        tokens=tokens,
        notification=messaging.Notification(title=title, body=body),
        data={str(k): str(v) for k, v in data.items()},
    )
    response = messaging.send_each_for_multicast(message, app=app)
    if response.failure_count:
        logger.warning("FCM delivery had %s failed token(s)", response.failure_count)


async def dispatch_push(session: AsyncSession, user_id: str, title: str, body: str, data: dict[str, Any]) -> None:
    """Best-effort push delivery; durable inbox rows remain authoritative."""
    if not settings.firebase_service_account_json:
        return
    try:
        result = await session.execute(
            text("select fcm_token from public.notification_devices where user_id = :user_id"),
            {"user_id": user_id},
        )
        tokens = [row[0] for row in result.all()]
        if tokens:
            await asyncio.to_thread(_send_fcm, tokens, title, body, data)
    except Exception:
        # Push is deliberately best-effort. A device-token lookup failure must
        # never turn an already-committed business operation into an API error.
        logger.exception("FCM push delivery failed; inbox notification remains available")


async def create_notification(
    session: AsyncSession,
    *,
    user_id: str,
    notification_type: str,
    title: str,
    body: str,
    data: dict[str, Any] | None = None,
) -> str:
    result = await session.execute(
        text("""
            insert into public.notifications (user_id, notification_type, title, body, data)
            values (:user_id, :type, :title, :body, cast(:data as jsonb))
            returning id::text
        """),
        {"user_id": user_id, "type": notification_type, "title": title,
         "body": body, "data": json.dumps(data or {})},
    )
    return result.scalar_one()


async def dispatch_trip_status_push(
    session: AsyncSession, trip_id: str, status: str
) -> None:
    """Fan out a trip lifecycle push to passengers with confirmed bookings."""
    result = await session.execute(text("""
        select distinct passenger_user_id::text
        from public.bookings where trip_id = :trip_id and status = 'confirmed'
    """), {"trip_id": trip_id})
    messages = {
        "boarding": ("Boarding has started", "Please be ready at the station."),
        "in_progress": ("Your bus has departed", "You can follow the bus in the app."),
        "completed": ("Your trip is complete", "Thank you for travelling with Ethio Bus."),
    }
    title, body = messages.get(status, ("Your bus trip has an update", "Open the app for details."))
    for row in result.all():
        await dispatch_push(
            session, str(row[0]), title, body,
            {"type": "trip.status_changed", "trip_id": trip_id, "status": status},
        )
