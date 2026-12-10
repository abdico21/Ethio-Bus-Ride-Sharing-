from uuid import UUID

from pydantic import BaseModel, Field
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session
from app.core.config import settings
from app.tickets.service import verify_signed_qr_payload

router = APIRouter()


@router.get("/me")
async def list_my_tickets(
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(
        text("""
            select t.id, t.booking_id, t.public_ticket_code, t.qr_payload_version,
                   t.qr_payload, t.issued_at, t.revoked_at,
                   b.trip_id, b.seat_id, b.status::text as booking_status,
                   b.amount_minor, b.currency, ts.seat_code, bt.departure_at
            from public.tickets t
            join public.bookings b on b.id = t.booking_id
            left join public.trip_seats ts on ts.id = b.seat_id
            left join public.bus_trips bt on bt.id = b.trip_id
            where b.passenger_user_id = :user_id
            order by t.issued_at desc
        """),
        {"user_id": user["user_id"]},
    )
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.get("/{ticket_id}")
async def get_my_ticket(
    ticket_id: UUID,
    user: dict = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    result = await session.execute(
        text("""
            select t.id, t.booking_id, t.public_ticket_code, t.qr_payload_version,
                   t.qr_payload, t.issued_at, t.revoked_at,
                   b.trip_id, b.seat_id, b.status::text as booking_status,
                   b.amount_minor, b.currency, ts.seat_code, bt.departure_at
            from public.tickets t
            join public.bookings b on b.id = t.booking_id
            left join public.trip_seats ts on ts.id = b.seat_id
            left join public.bus_trips bt on bt.id = b.trip_id
            where t.id = :ticket_id and b.passenger_user_id = :user_id
        """),
        {"ticket_id": str(ticket_id), "user_id": user["user_id"]},
    )
    ticket = result.mappings().first()
    if not ticket:
        raise HTTPException(status_code=404, detail="Ticket not found")
    return dict(ticket)


class TicketScanRequest(BaseModel):
    qr_payload: str = Field(min_length=20, max_length=4096)
    device_id: str | None = Field(default=None, max_length=128)


@router.post("/scan")
async def scan_ticket(
    payload: TicketScanRequest,
    user: dict = Depends(require_roles("driver", "operator")),
    session: AsyncSession = Depends(get_session),
):
    """Validate a boarding QR and atomically consume its one-time admission."""
    if not settings.ticket_signing_secret or len(settings.ticket_signing_secret.encode("utf-8")) < 32:
        raise HTTPException(status_code=503, detail="Ticket verification is not configured")
    if not verify_signed_qr_payload(payload.qr_payload, settings.ticket_signing_secret):
        raise HTTPException(status_code=400, detail="Invalid ticket QR signature")

    import json

    claims = json.loads(payload.qr_payload).get("claims", {})
    booking_id = claims.get("booking_id")
    ticket_code = claims.get("ticket_code")
    if not booking_id or not ticket_code:
        raise HTTPException(status_code=400, detail="Ticket QR is missing required claims")

    try:
        ticket_result = await session.execute(
            text("""
                select t.id::text as ticket_id, t.booking_id::text as booking_id,
                       t.public_ticket_code, t.qr_payload, t.revoked_at,
                       b.status::text as booking_status, b.trip_id::text as trip_id,
                       bt.status::text as trip_status, bt.driver_user_id::text as driver_user_id,
                       v.status::text as vehicle_status,
                       v.operator_id::text as operator_id,
                       op.owner_user_id::text as operator_owner_user_id
                from public.tickets t
                join public.bookings b on b.id = t.booking_id
                join public.bus_trips bt on bt.id = b.trip_id
                join public.vehicles v on v.id = bt.vehicle_id
                left join public.operators op on op.id = v.operator_id
                where t.public_ticket_code = :ticket_code
                  and t.booking_id = :booking_id
                for update of t, b, bt, v
            """),
            {"ticket_code": ticket_code, "booking_id": booking_id},
        )
        ticket = ticket_result.mappings().first()
        if not ticket:
            raise HTTPException(status_code=404, detail="Ticket not found")

        # A driver may scan only their assigned trip. An operator may scan trips
        # operated by an organization they own. Roles alone never grant global access.
        is_driver = "driver" in user["roles"] and ticket["driver_user_id"] == user["user_id"]
        is_operator = "operator" in user["roles"] and ticket["operator_owner_user_id"] == user["user_id"]
        if not (is_driver or is_operator):
            await session.rollback()
            raise HTTPException(status_code=403, detail="You are not assigned to this trip")

        # Serialize operator ownership changes with admission. The vehicle row is
        # already locked above; lock the owning operator row before accepting.
        if is_operator and not is_driver:
            operator_result = await session.execute(
                text("""
                    select id
                    from public.operators
                    where id = :operator_id and owner_user_id = :user_id
                    for update
                """),
                {"operator_id": ticket["operator_id"], "user_id": user["user_id"]},
            )
            if not operator_result.mappings().first():
                await session.rollback()
                raise HTTPException(status_code=403, detail="You are not assigned to this trip")

        # Compare the full stored payload as well as its HMAC to prevent accepting
        # a valid but stale/replaced code that is no longer the database ticket.
        if ticket["qr_payload"] != payload.qr_payload:
            await session.rollback()
            raise HTTPException(status_code=400, detail="Ticket QR does not match the issued ticket")

        rejection_reason = None
        if ticket["revoked_at"] is not None:
            rejection_reason = "ticket_revoked"
        elif ticket["booking_status"] != "confirmed":
            rejection_reason = "booking_not_confirmed"
        elif ticket["vehicle_status"] != "verified":
            rejection_reason = "vehicle_not_verified"
        elif ticket["trip_status"] not in {"boarding", "in_progress"}:
            rejection_reason = "trip_not_boarding"

        if rejection_reason:
            await session.execute(
                text("""
                    insert into public.ticket_scans (ticket_id, scanned_by, result, device_id)
                    values (:ticket_id, :scanned_by, 'rejected', :device_id)
                """),
                {"ticket_id": ticket["ticket_id"], "scanned_by": user["user_id"], "device_id": payload.device_id},
            )
            await session.commit()
            return {"result": "rejected", "reason": rejection_reason, "ticket_code": ticket_code}

        previous = await session.execute(
            text("select id from public.ticket_scans where ticket_id = :ticket_id and result = 'accepted' limit 1"),
            {"ticket_id": ticket["ticket_id"]},
        )
        if previous.first():
            await session.execute(
                text("""
                    insert into public.ticket_scans (ticket_id, scanned_by, result, device_id)
                    values (:ticket_id, :scanned_by, 'duplicate', :device_id)
                """),
                {"ticket_id": ticket["ticket_id"], "scanned_by": user["user_id"], "device_id": payload.device_id},
            )
            await session.commit()
            return {"result": "duplicate", "reason": "ticket_already_used", "ticket_code": ticket_code}

        await session.execute(
            text("""
                insert into public.ticket_scans (ticket_id, scanned_by, result, device_id)
                values (:ticket_id, :scanned_by, 'accepted', :device_id)
            """),
            {"ticket_id": ticket["ticket_id"], "scanned_by": user["user_id"], "device_id": payload.device_id},
        )
        await session.execute(
            text("""
                insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
                values (:actor, 'ticket.boarding.accepted', 'ticket', :ticket_id, cast(:metadata as jsonb))
            """),
            {"actor": user["user_id"], "ticket_id": ticket["ticket_id"],
             "metadata": json.dumps({"trip_id": ticket["trip_id"], "device_id": payload.device_id})},
        )
        await session.commit()
        return {"result": "accepted", "ticket_code": ticket_code, "trip_id": ticket["trip_id"]}
    except HTTPException:
        raise
    except Exception as exc:
        await session.rollback()
        raise HTTPException(status_code=503, detail="Ticket scanning is temporarily unavailable") from exc
