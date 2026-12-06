from __future__ import annotations

import hashlib
import hmac
import json
import secrets
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession


def build_signed_qr_payload(
    *, booking_id: str, public_ticket_code: str, issued_at: datetime, secret: str
) -> str:
    key = secret.encode("utf-8")
    if len(key) < 32:
        raise ValueError("TICKET_SIGNING_SECRET must contain at least 32 bytes")
    claims = {
        "v": 1,
        "booking_id": str(booking_id),
        "ticket_code": public_ticket_code,
        "issued_at": issued_at.astimezone(timezone.utc).isoformat(),
    }
    canonical = json.dumps(claims, sort_keys=True, separators=(",", ":")).encode("utf-8")
    signature = hmac.new(key, canonical, hashlib.sha256).hexdigest()
    return json.dumps(
        {"claims": claims, "signature": signature},
        sort_keys=True,
        separators=(",", ":"),
    )


def verify_signed_qr_payload(payload: str, secret: str) -> bool:
    try:
        key = secret.encode("utf-8")
        if len(key) < 32:
            return False
        envelope = json.loads(payload)
        claims = envelope["claims"]
        signature = envelope["signature"]
        canonical = json.dumps(claims, sort_keys=True, separators=(",", ":")).encode("utf-8")
        expected = hmac.new(key, canonical, hashlib.sha256).hexdigest()
        return isinstance(signature, str) and hmac.compare_digest(signature, expected)
    except (KeyError, TypeError, ValueError, json.JSONDecodeError):
        return False


async def issue_ticket_for_confirmed_booking(
    db: AsyncSession, *, booking_id: str, signing_secret: str
) -> dict[str, Any]:
    """Create one signed ticket for a confirmed booking, idempotently.

    The caller owns the surrounding transaction. Ticket creation therefore commits
    atomically with payment confirmation when called from the payment webhook.
    """
    if len(signing_secret.encode("utf-8")) < 32:
        raise ValueError("Ticket signing is not configured with a strong secret")

    existing_result = await db.execute(
        text("""
            select id::text as id, booking_id::text as booking_id,
                   public_ticket_code, qr_payload, issued_at, revoked_at
            from public.tickets where booking_id = :booking_id
            for update
        """),
        {"booking_id": booking_id},
    )
    existing = existing_result.mappings().first()
    if existing:
        return dict(existing)

    booking_result = await db.execute(
        text("select status::text as status from public.bookings where id = :booking_id for update"),
        {"booking_id": booking_id},
    )
    booking = booking_result.mappings().first()
    if not booking or booking["status"] != "confirmed":
        raise ValueError("Only confirmed bookings can receive tickets")

    code = secrets.token_urlsafe(18)
    issued_at = datetime.now(timezone.utc)
    qr_payload = build_signed_qr_payload(
        booking_id=booking_id,
        public_ticket_code=code,
        issued_at=issued_at,
        secret=signing_secret,
    )
    inserted = await db.execute(
        text("""
            insert into public.tickets
              (booking_id, public_ticket_code, qr_payload_version, qr_payload, issued_at)
            values (:booking_id, :code, 1, :qr_payload, :issued_at)
            on conflict (booking_id) do nothing
            returning id::text as id, booking_id::text as booking_id,
                      public_ticket_code, qr_payload, issued_at, revoked_at
        """),
        {
            "booking_id": booking_id,
            "code": code,
            "qr_payload": qr_payload,
            "issued_at": issued_at,
        },
    )
    ticket = inserted.mappings().first()
    if ticket:
        return dict(ticket)

    # Another concurrent transaction may have issued the unique booking ticket.
    retry = await db.execute(
        text("""
            select id::text as id, booking_id::text as booking_id,
                   public_ticket_code, qr_payload, issued_at, revoked_at
            from public.tickets where booking_id = :booking_id
        """),
        {"booking_id": booking_id},
    )
    ticket = retry.mappings().first()
    if not ticket:
        raise RuntimeError("Ticket insert conflict could not be reconciled")
    return dict(ticket)
