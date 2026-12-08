"""FastAPI payment routes built with injected project dependencies.

Mount by calling create_payment_router() from the existing v1 router. Supplying the
project's existing auth/session dependencies avoids duplicating authentication logic.
No provider is configured by default, so checkout returns HTTP 503 safely.
"""
from __future__ import annotations

import hashlib
from datetime import datetime, timezone
from typing import Any, Callable
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Request, Response, status
from pydantic import BaseModel, ConfigDict
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from .registry import PaymentProviderRegistry
from .validation import validate_idempotency_key, validate_provider_code
from app.core.config import settings
from app.tickets.service import issue_ticket_for_confirmed_booking


class PaymentCreateBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    provider: str


def create_payment_router(
    *,
    get_db_session: Callable[..., Any],
    require_passenger: Callable[..., Any],
    user_id_getter: Callable[[Any], str],
    providers: PaymentProviderRegistry | None = None,
) -> APIRouter:
    router = APIRouter(tags=["payments"])
    registry = providers or PaymentProviderRegistry()

    @router.get("/payments/methods")
    async def list_payment_methods(
        principal: Any = Depends(require_passenger),
    ) -> dict[str, Any]:
        """List supported payment choices without implying that checkout is enabled.

        Real-money processing remains disabled until a provider is configured.
        Bank transfer also requires verified receiving-account details and an
        operator reconciliation workflow before it can be offered to passengers.
        """
        methods = [
            {
                "code": "bank_transfer",
                "name": "Bank transfer",
                "enabled": False,
                "availability": "setup_required",
                "note": "Receiving account and manual reconciliation workflow are not configured.",
            },
            {
                "code": "telebirr",
                "name": "Telebirr",
                "enabled": False,
                "availability": "merchant_setup_required",
                "note": "Official merchant onboarding and test credentials are required.",
            },
            {
                "code": "chapa",
                "name": "Chapa",
                "enabled": False,
                "availability": "merchant_setup_required",
                "note": "Merchant credentials and verified webhook configuration are required.",
            },
            {
                "code": "awash_bank_pro",
                "name": "Awash Bank Pro",
                "enabled": False,
                "availability": "integration_review_required",
                "note": "Official merchant API documentation and test access are required.",
            },
            {
                "code": "cbe_birr",
                "name": "CBE Birr / Wallet",
                "enabled": False,
                "availability": "integration_review_required",
                "note": "Official merchant API documentation and test access are required.",
            },
        ]
        return {
            "items": methods,
            "payments_enabled": bool(registry.configured_names()),
            "live_payments_enabled": False,
        }

    @router.get("/payments/providers")
    async def list_payment_providers(
        principal: Any = Depends(require_passenger),
    ) -> dict[str, Any]:
        """Expose only server-registered checkout providers to the signed-in passenger."""
        names = list(registry.configured_names())
        return {"items": names, "payments_enabled": bool(names)}

    @router.post(
        "/bookings/{booking_id}/payments",
        status_code=status.HTTP_201_CREATED,
    )
    async def create_payment(
        booking_id: UUID,
        body: PaymentCreateBody,
        response: Response,
        idempotency_key: str = Header(alias="Idempotency-Key"),
        principal: Any = Depends(require_passenger),
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, Any]:
        try:
            idem = validate_idempotency_key(idempotency_key)
            provider_code = validate_provider_code(body.provider)
        except ValueError as exc:
            raise HTTPException(422, str(exc)) from exc

        adapter = registry.get(provider_code)
        if adapter is None:
            raise HTTPException(
                status_code=503,
                detail={"code": "payment_provider_not_configured"},
            )

        passenger_id = user_id_getter(principal)
        try:
            booking_result = await db.execute(
                text("""
                    select b.id::text as id, b.passenger_user_id::text as passenger_user_id,
                           b.trip_id::text as trip_id, b.status::text as booking_status,
                           b.amount_minor, b.currency, b.created_at,
                           t.status::text as trip_status, t.departure_at
                    from public.bookings b
                    left join public.bus_trips t on t.id = b.trip_id
                    where b.id = :booking_id
                    for update of b
                """),
                {"booking_id": str(booking_id)},
            )
            booking = booking_result.mappings().first()
            if not booking:
                raise HTTPException(404, "Booking not found")
            if booking["passenger_user_id"] != str(passenger_id):
                raise HTTPException(403, "Booking does not belong to this passenger")
            if booking["booking_status"] != "pending" or not booking["trip_id"]:
                raise HTTPException(409, "Booking is not payable")
            if booking["created_at"] is None or (datetime.now(timezone.utc) - booking["created_at"]).total_seconds() > 600:
                raise HTTPException(409, "Booking hold has expired")
            if booking["trip_status"] not in {"scheduled", "boarding"}:
                raise HTTPException(409, "Trip is not accepting payment")
            if booking["departure_at"] is None or booking["departure_at"] <= datetime.now(timezone.utc):
                raise HTTPException(409, "Trip departure has passed")

            existing_result = await db.execute(
                text("""
                    select id::text as id, booking_id::text as booking_id,
                           provider, status::text as status, amount_minor, currency,
                           provider_reference, checkout_url, expires_at
                    from public.payments
                    where payer_user_id = :payer_id and idempotency_key = :idem
                    for update
                """),
                {"payer_id": str(passenger_id), "idem": idem},
            )
            payment = existing_result.mappings().first()
            if payment:
                if (payment["booking_id"] != str(booking_id)
                        or payment["provider"] != provider_code
                        or payment["amount_minor"] != booking["amount_minor"]
                        or payment["currency"] != booking["currency"]):
                    raise HTTPException(409, "Idempotency-Key was already used for a different payment")
                if payment["status"] in {"succeeded", "refunded"}:
                    await db.commit()
                    response.status_code = status.HTTP_200_OK
                    return _safe_payment(payment)
                if payment["status"] == "pending" and payment["checkout_url"]:
                    await db.commit()
                    response.status_code = status.HTTP_200_OK
                    return _safe_payment(payment)
                payment_id = payment["id"]
            else:
                open_result = await db.execute(
                    text("""
                        select id::text from public.payments
                        where booking_id = :booking_id and status::text in ('initiated', 'pending')
                        limit 1 for update
                    """),
                    {"booking_id": str(booking_id)},
                )
                if open_result.first():
                    raise HTTPException(409, "A payment attempt is already in progress for this booking")

                inserted = await db.execute(
                    text("""
                        insert into public.payments
                          (booking_id, payer_user_id, provider, status, amount_minor, currency, idempotency_key)
                        values
                          (:booking_id, :payer_id, :provider, 'initiated', :amount_minor, :currency, :idem)
                        returning id::text
                    """),
                    {
                        "booking_id": str(booking_id),
                        "payer_id": str(passenger_id),
                        "provider": provider_code,
                        "amount_minor": booking["amount_minor"],
                        "currency": booking["currency"],
                        "idem": idem,
                    },
                )
                payment_id = inserted.scalar_one()
            # Persist the attempt before calling an external provider. Provider adapters
            # must use payment_id as their own idempotency key to tolerate network retries.
            await db.commit()
        except HTTPException:
            await db.rollback()
            raise
        except Exception as exc:
            await db.rollback()
            raise HTTPException(503, "Unable to create payment attempt") from exc

        try:
            checkout = await adapter.create_checkout(
                payment_id=payment_id,
                booking_id=str(booking_id),
                amount_minor=int(booking["amount_minor"]),
                currency=str(booking["currency"]),
                idempotency_key=payment_id,
            )
            if not checkout.provider_reference or not checkout.checkout_url.startswith("https://"):
                raise ValueError("Provider returned an invalid checkout session")
            await db.execute(
                text("""
                    update public.payments
                    set provider_reference = :reference,
                        checkout_url = :checkout_url,
                        expires_at = :expires_at,
                        status = 'pending', updated_at = now()
                    where id = :payment_id and status::text in ('initiated', 'pending')
                """),
                {
                    "reference": checkout.provider_reference,
                    "checkout_url": checkout.checkout_url,
                    "expires_at": checkout.expires_at,
                    "payment_id": payment_id,
                },
            )
            await db.commit()
        except Exception as exc:
            # Leave the attempt in initiated state if provider outcome is ambiguous.
            # A retry reuses payment_id; the provider must honor that idempotency key.
            await db.rollback()
            raise HTTPException(503, {"code": "checkout_initialization_pending", "payment_id": payment_id}) from exc

        return {
            "id": payment_id,
            "booking_id": str(booking_id),
            "provider": provider_code,
            "status": "pending",
            "amount_minor": int(booking["amount_minor"]),
            "currency": str(booking["currency"]),
            "checkout_url": checkout.checkout_url,
            "expires_at": checkout.expires_at.isoformat() if checkout.expires_at else None,
        }

    @router.get("/payments/{payment_id}")
    async def get_payment(
        payment_id: UUID,
        principal: Any = Depends(require_passenger),
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, Any]:
        result = await db.execute(
            text("""
                select id::text as id, booking_id::text as booking_id, provider,
                       status::text as status, amount_minor, currency,
                       provider_reference, checkout_url, expires_at, created_at, updated_at
                from public.payments
                where id = :payment_id and payer_user_id = :payer_id
            """),
            {"payment_id": str(payment_id), "payer_id": user_id_getter(principal)},
        )
        payment = result.mappings().first()
        if not payment:
            raise HTTPException(404, "Payment not found")
        return _safe_payment(payment)

    @router.post("/payments/webhooks/{provider}")
    async def payment_webhook(
        provider: str,
        request: Request,
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, bool]:
        try:
            provider_code = validate_provider_code(provider)
        except ValueError as exc:
            raise HTTPException(404, "Unknown provider") from exc
        adapter = registry.get(provider_code)
        if adapter is None:
            raise HTTPException(404, "Unknown provider")

        raw_body = await request.body()
        if len(raw_body) > 64 * 1024:
            raise HTTPException(413, "Webhook payload too large")
        try:
            event = await adapter.verify_webhook(
                raw_body=raw_body,
                headers={k.lower(): v for k, v in request.headers.items()},
            )
        except Exception as exc:
            raise HTTPException(401, "Invalid provider signature") from exc
        if not event.provider_event_id or not event.provider_reference:
            raise HTTPException(400, "Invalid provider event")

        digest = hashlib.sha256(raw_body).hexdigest()
        try:
            event_insert = await db.execute(
                text("""
                    insert into public.payment_webhook_events
                      (provider, provider_event_id, provider_reference, event_type, payload_sha256)
                    values (:provider, :event_id, :reference, :event_type, :digest)
                    on conflict (provider, provider_event_id) do nothing
                    returning id::text
                """),
                {
                    "provider": provider_code,
                    "event_id": event.provider_event_id,
                    "reference": event.provider_reference,
                    "event_type": event.event_type,
                    "digest": digest,
                },
            )
            event_id = event_insert.scalar_one_or_none()
            if event_id is None:
                existing = await db.execute(
                    text("""
                        select id::text, processing_status
                        from public.payment_webhook_events
                        where provider = :provider and provider_event_id = :event_id
                        for update
                    """),
                    {"provider": provider_code, "event_id": event.provider_event_id},
                )
                prior = existing.mappings().first()
                if prior and prior["processing_status"] == "processed":
                    await db.commit()
                    return {"accepted": True}
                event_id = prior["id"] if prior else None
            await db.commit()
        except Exception as exc:
            await db.rollback()
            raise HTTPException(503, "Unable to record provider event") from exc

        try:
            verified = await adapter.lookup_transaction(provider_reference=event.provider_reference)
            expected_merchant = registry.expected_merchant_account(provider_code)
            if not expected_merchant or verified.merchant_account_id != expected_merchant:
                await _mark_event(db, event_id, "failed", "merchant_account_mismatch_or_unconfigured")
                return {"accepted": True}
            if (verified.provider_reference != event.provider_reference
                    or verified.status.lower() != "succeeded"
                    or verified.amount_minor < 0
                    or not verified.currency):
                await _mark_event(db, event_id, "ignored", "provider_transaction_not_successful")
                return {"accepted": True}

            payment_result = await db.execute(
                text("""
                    select id::text as id, booking_id::text as booking_id,
                           amount_minor, currency, status::text as status
                    from public.payments
                    where provider = :provider and provider_reference = :reference
                    for update
                """),
                {"provider": provider_code, "reference": event.provider_reference},
            )
            payment = payment_result.mappings().first()
            if not payment:
                await _mark_event(db, event_id, "ignored", "payment_reference_not_found")
                return {"accepted": True}
            if int(payment["amount_minor"]) != int(verified.amount_minor) or payment["currency"] != verified.currency:
                await _mark_event(db, event_id, "failed", "amount_or_currency_mismatch")
                return {"accepted": True}
            if payment["status"] == "succeeded":
                confirmed_booking = await db.execute(
                    text("select status::text as status from public.bookings where id = :booking_id for update"),
                    {"booking_id": payment["booking_id"]},
                )
                confirmed = confirmed_booking.mappings().first()
                if confirmed and confirmed["status"] == "confirmed":
                    await issue_ticket_for_confirmed_booking(
                        db, booking_id=payment["booking_id"],
                        signing_secret=settings.ticket_signing_secret,
                    )
                await _mark_event(db, event_id, "processed", None)
                return {"accepted": True}

            booking_result = await db.execute(
                text("""
                    select id::text as id, status::text as status, created_at
                    from public.bookings where id = :booking_id for update
                """),
                {"booking_id": payment["booking_id"]},
            )
            booking = booking_result.mappings().first()
            await db.execute(
                text("""
                    update public.payments
                    set status = 'succeeded', updated_at = now()
                    where id = :payment_id
                """),
                {"payment_id": payment["id"]},
            )
            late_success = (
                not booking or booking["status"] != "pending" or booking["created_at"] is None
                or (datetime.now(timezone.utc) - booking["created_at"]).total_seconds() > 600
            )
            if not late_success:
                await db.execute(
                    text("update public.bookings set status = 'confirmed', updated_at = now() where id = :id and status::text = 'pending'"),
                    {"id": payment["booking_id"]},
                )
                await issue_ticket_for_confirmed_booking(
                    db, booking_id=payment["booking_id"],
                    signing_secret=settings.ticket_signing_secret,
                )
            elif booking and booking["status"] == "pending":
                # A verified late charge is recorded as succeeded, but the stale seat
                # hold is cancelled. Do not issue a ticket; reconcile/refund separately.
                await db.execute(
                    text("update public.bookings set status = 'cancelled', updated_at = now() where id = :id and status::text = 'pending'"),
                    {"id": payment["booking_id"]},
                )
            await _mark_event(
                db,
                event_id,
                "processed",
                "late_success_refund_review_required" if late_success else None,
            )
            return {"accepted": True}
        except HTTPException:
            raise
        except Exception as exc:
            await db.rollback()
            raise HTTPException(503, "Provider event processing failed") from exc

    return router


async def _mark_event(db: AsyncSession, event_id: str | None, outcome: str, failure_code: str | None) -> None:
    if not event_id:
        await db.rollback()
        return
    await db.execute(
        text("""
            update public.payment_webhook_events
            set processing_status = :outcome, processed_at = now(), failure_code = :failure_code
            where id = :event_id
        """),
        {"outcome": outcome, "failure_code": failure_code, "event_id": event_id},
    )
    await db.commit()


def _safe_payment(payment: Any, *, include_checkout: bool = True) -> dict[str, Any]:
    result = {
        "id": payment["id"],
        "booking_id": payment["booking_id"],
        "provider": payment["provider"],
        "status": payment["status"],
        "amount_minor": int(payment["amount_minor"]),
        "currency": payment["currency"],
        "provider_reference": payment["provider_reference"],
        "expires_at": payment.get("expires_at").isoformat() if payment.get("expires_at") else None,
        "created_at": payment.get("created_at").isoformat() if payment.get("created_at") else None,
        "updated_at": payment.get("updated_at").isoformat() if payment.get("updated_at") else None,
    }
    if include_checkout:
        result["checkout_url"] = payment.get("checkout_url")
    return result
