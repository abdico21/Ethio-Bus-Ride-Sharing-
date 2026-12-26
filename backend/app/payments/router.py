"""FastAPI payment routes built with injected project dependencies.

Mount by calling create_payment_router() from the existing v1 router. Supplying the
project's existing auth/session dependencies avoids duplicating authentication logic.
No provider is configured by default, so checkout returns HTTP 503 safely.
"""
from __future__ import annotations

import hashlib
import logging
from datetime import datetime, timezone
from typing import Any, Callable
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response, status
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from .registry import PaymentProviderRegistry
from .validation import validate_idempotency_key, validate_provider_code
from app.core.config import settings
from app.tickets.service import issue_ticket_for_confirmed_booking

logger = logging.getLogger(__name__)


def _successful_payment_reconciliation_code(booking_status: str | None) -> str | None:
    """Keep successful charges visible for reconciliation unless the booking is confirmed."""
    if booking_status != "confirmed":
        return "payment_succeeded_booking_not_confirmed"
    return None


def _payment_attempt_retry_action(payment_status: str, checkout_url: str | None) -> str:
    """Classify an idempotent checkout retry without reviving terminal attempts."""
    if payment_status == "succeeded":
        return "return_existing"
    if payment_status == "pending" and checkout_url:
        return "return_existing"
    if payment_status in {"initiated", "pending"}:
        return "retry_checkout"
    return "reject_terminal"


def _payment_state_can_be_confirmed(payment_status: str) -> bool:
    """Only an open payment attempt may transition to succeeded."""
    return payment_status in {"initiated", "pending"}


def _bank_transfer_retry_matches(prior: Any, body: BankTransferSubmissionBody) -> bool:
    """An idempotent retry must exactly match the original passenger request."""
    return (
        prior["provider"] == "bank_transfer"
        and prior["submission_id"] is not None
        and prior["booking_id"] == str(body.booking_id)
        and prior["transfer_reference"] == body.transfer_reference.strip()
        and prior["sender_name"] == body.sender_name.strip()
        and prior["sender_bank_name"] == body.sender_bank_name.strip()
        and prior["sender_account_last4"] == body.sender_account_last4
    )


def _payment_success_requires_reconciliation(
    *,
    booking_status: str | None,
    booking_created_at: datetime | None,
    payment_expires_at: datetime | None,
    now: datetime,
) -> bool:
    """Quarantine callbacks received after expiry when provider time is unavailable."""
    return (
        booking_status != "pending"
        or booking_created_at is None
        or (now - booking_created_at).total_seconds() > 600
        or (payment_expires_at is not None and payment_expires_at <= now)
    )


class PaymentCreateBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    provider: str


class BankTransferSubmissionBody(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    booking_id: UUID
    transfer_reference: str = Field(min_length=6, max_length=100, pattern=r"^[A-Za-z0-9._/-]+$")
    sender_name: str = Field(min_length=2, max_length=120)
    sender_bank_name: str = Field(default="Unknown (legacy app)", min_length=2, max_length=100)
    sender_account_last4: str = Field(pattern=r"^[0-9]{4}$")


class BankTransferProofBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    object_path: str = Field(min_length=1, max_length=500)


class BankTransferDecisionBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    decision: str = Field(pattern=r"^(approved|rejected)$")
    review_note: str = Field(min_length=5, max_length=1000)


def create_payment_router(
    *,
    get_db_session: Callable[..., Any],
    require_passenger: Callable[..., Any],
    user_id_getter: Callable[[Any], str],
    require_operator: Callable[..., Any] | None = None,
    providers: PaymentProviderRegistry | None = None,
) -> APIRouter:
    router = APIRouter(tags=["payments"])
    registry = providers or PaymentProviderRegistry()
    operator_dependency = require_operator or require_passenger
    bank_transfer_ready = bool(
        settings.bank_transfer_submissions_enabled
        and settings.bank_transfer_bank_name.strip()
        and settings.bank_transfer_account_name.strip()
        and settings.bank_transfer_account_number.strip()
        and len((settings.ticket_signing_secret or "").encode("utf-8")) >= 32
    )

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
                "enabled": bank_transfer_ready,
                "availability": "manual_review_enabled" if bank_transfer_ready else "setup_required",
                "note": "Operator verifies each transfer against the receiving bank statement." if bank_transfer_ready else "Receiving account details and the manual review workflow are not configured.",
            },
            {
                "code": "telebirr",
                "name": "Telebirr",
                "enabled": False,
                "availability": "merchant_setup_required",
                "note": "Official merchant onboarding and test credentials are required.",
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
            "payments_enabled": bool(registry.configured_names()) or bank_transfer_ready,
            "live_payments_enabled": False,
            "bank_transfer_instructions": ({
                "bank_name": settings.bank_transfer_bank_name,
                "account_name": settings.bank_transfer_account_name,
                "account_number": settings.bank_transfer_account_number,
                "currency": "ETB",
            } if bank_transfer_ready else None),
        }

    @router.post("/payments/bank-transfer-submissions", status_code=status.HTTP_201_CREATED)
    async def submit_bank_transfer(
        body: BankTransferSubmissionBody,
        idempotency_key: str = Header(alias="Idempotency-Key"),
        principal: Any = Depends(require_passenger),
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, Any]:
        if not bank_transfer_ready:
            raise HTTPException(503, {"code": "bank_transfer_not_configured"})
        try:
            idem = validate_idempotency_key(idempotency_key)
        except ValueError as exc:
            raise HTTPException(422, str(exc)) from exc
        payer_id = user_id_getter(principal)
        try:
            # Return the original result for an exact retry. Reusing the same key
            # with a different booking or transfer payload is a conflict.
            prior_result = await db.execute(text("""
                select p.id::text as payment_id, p.provider, p.booking_id::text as booking_id,
                       s.id::text as submission_id, s.operator_id::text as operator_id,
                       s.status, s.transfer_reference, s.sender_name, s.sender_bank_name, s.sender_account_last4,
                       s.declared_amount_minor, s.currency, s.created_at
                from public.payments p
                left join public.bank_transfer_submissions s on s.payment_id = p.id
                where p.payer_user_id = :payer_id and p.idempotency_key = :idem
                for update of p
            """), {"payer_id": str(payer_id), "idem": idem})
            prior = prior_result.mappings().first()
            if prior:
                if not _bank_transfer_retry_matches(prior, body):
                    raise HTTPException(409, "Idempotency-Key was already used for a different payment request")
                await db.commit()
                return {
                    "id": prior["submission_id"],
                    "payment_id": prior["payment_id"],
                    "booking_id": prior["booking_id"],
                    "status": prior["status"],
                    "operator_id": prior["operator_id"],
                    "amount_minor": int(prior["declared_amount_minor"]),
                    "currency": str(prior["currency"]),
                    "created_at": prior["created_at"],
                }

            result = await db.execute(text("""
                select b.id::text as booking_id, b.passenger_user_id::text as payer_id,
                       b.status::text as booking_status, b.amount_minor, b.currency,
                       b.created_at, t.id::text as trip_id, t.status::text as trip_status,
                       t.departure_at, op.id::text as operator_id
                from public.bookings b
                join public.bus_trips t on t.id = b.trip_id
                join public.vehicles v on v.id = t.vehicle_id
                join public.operators op on op.id = v.operator_id
                where b.id = :booking_id
                for update of b
            """), {"booking_id": str(body.booking_id)})
            booking = result.mappings().first()
            if not booking:
                raise HTTPException(404, "Booking not found")
            if booking["payer_id"] != str(payer_id):
                raise HTTPException(403, "Booking does not belong to this passenger")
            if booking["booking_status"] != "pending":
                raise HTTPException(409, "Booking is not awaiting payment")
            if booking["created_at"] is None or (datetime.now(timezone.utc) - booking["created_at"]).total_seconds() > 600:
                raise HTTPException(409, "Booking hold has expired")
            if booking["trip_status"] not in {"scheduled", "boarding"} or booking["departure_at"] <= datetime.now(timezone.utc):
                raise HTTPException(409, "Trip is not accepting payment")
            existing = await db.execute(text("""
                select id::text as id, status from public.bank_transfer_submissions
                where booking_id = :booking_id and payer_user_id = :payer_id
                for update
            """), {"booking_id": str(body.booking_id), "payer_id": str(payer_id)})
            if existing.first():
                raise HTTPException(409, "A bank transfer submission already exists for this booking")
            payment_result = await db.execute(text("""
                insert into public.payments
                  (booking_id, payer_user_id, provider, provider_reference, status,
                   amount_minor, currency, idempotency_key, expires_at, updated_at)
                values
                  (:booking_id, :payer_id, 'bank_transfer', :reference, 'pending',
                   :amount, :currency, :idem, now() + interval '24 hours', now())
                returning id::text as id
            """), {"booking_id": str(body.booking_id), "payer_id": str(payer_id),
                   "reference": body.transfer_reference.strip(), "amount": booking["amount_minor"],
                   "currency": booking["currency"], "idem": idem})
            payment_id = payment_result.mappings().one()["id"]
            submission = await db.execute(text("""
                insert into public.bank_transfer_submissions
                  (payment_id, booking_id, payer_user_id, operator_id, transfer_reference,
                   sender_name, sender_bank_name, sender_account_last4, declared_amount_minor, currency, expires_at)
                values (:payment_id, :booking_id, :payer_id, :operator_id, :reference,
                        :sender_name, :sender_bank, :last4, :amount, :currency, now() + interval '24 hours')
                returning id::text as id, status, created_at
            """), {"payment_id": payment_id, "booking_id": str(body.booking_id),
                   "payer_id": str(payer_id), "operator_id": booking["operator_id"],
                   "reference": body.transfer_reference.strip(), "sender_name": body.sender_name.strip(),
                   "sender_bank": body.sender_bank_name.strip(), "last4": body.sender_account_last4, "amount": booking["amount_minor"],
                   "currency": booking["currency"]})
            row = submission.mappings().one()
            await db.commit()
            return {"id": row["id"], "payment_id": payment_id, "booking_id": str(body.booking_id),
                    "status": row["status"], "operator_id": booking["operator_id"], "amount_minor": int(booking["amount_minor"]),
                    "currency": str(booking["currency"]), "created_at": row["created_at"]}
        except HTTPException:
            await db.rollback()
            raise
        except IntegrityError as exc:
            # A concurrent request may have won the unique idempotency-key race.
            # Re-read after rollback: an exact retry returns that committed result;
            # a different payload or duplicate transfer reference remains a conflict.
            await db.rollback()
            try:
                retry_result = await db.execute(text("""
                    select p.id::text as payment_id, p.provider, p.booking_id::text as booking_id,
                           s.id::text as submission_id, s.operator_id::text as operator_id,
                           s.status, s.transfer_reference, s.sender_name, s.sender_bank_name, s.sender_account_last4,
                           s.declared_amount_minor, s.currency, s.created_at
                    from public.payments p
                    left join public.bank_transfer_submissions s on s.payment_id = p.id
                    where p.payer_user_id = :payer_id and p.idempotency_key = :idem
                    for update of p
                """), {"payer_id": str(payer_id), "idem": idem})
                retry = retry_result.mappings().first()
                if retry:
                    if not _bank_transfer_retry_matches(retry, body):
                        raise HTTPException(409, "Idempotency-Key was already used for a different payment request")
                    await db.commit()
                    return {
                        "id": retry["submission_id"],
                        "payment_id": retry["payment_id"],
                        "booking_id": retry["booking_id"],
                        "status": retry["status"],
                        "operator_id": retry["operator_id"],
                        "amount_minor": int(retry["declared_amount_minor"]),
                        "currency": str(retry["currency"]),
                        "created_at": retry["created_at"],
                    }
            except HTTPException:
                await db.rollback()
                raise
            except Exception as retry_exc:
                await db.rollback()
                raise HTTPException(503, "Unable to recover concurrent bank-transfer submission") from retry_exc
            raise HTTPException(409, "This transfer reference or idempotency key has already been used") from exc
        except Exception as exc:
            await db.rollback()
            raise HTTPException(503, "Unable to submit bank transfer for review") from exc

    @router.post("/payments/bank-transfer-submissions/{submission_id}/proof")
    async def attach_bank_transfer_proof(
        submission_id: UUID,
        body: BankTransferProofBody,
        principal: Any = Depends(require_passenger),
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, Any]:
        payer_id = str(user_id_getter(principal))
        try:
            result = await db.execute(text("""
                select id::text as id, booking_id::text as booking_id,
                       operator_id::text as operator_id, status, proof_object_path
                from public.bank_transfer_submissions
                where id = :id and payer_user_id = :payer_id
                for update
            """), {"id": str(submission_id), "payer_id": payer_id})
            row = result.mappings().first()
            if not row:
                raise HTTPException(404, "Bank transfer submission not found")
            if row["status"] != "pending":
                raise HTTPException(409, "Proof can only be attached to a pending transfer")

            parts = body.object_path.split("/")
            if len(parts) != 4 or parts[:3] != [payer_id, row["operator_id"], row["booking_id"]]:
                raise HTTPException(422, "Proof object path does not match this booking")
            filename = parts[3]
            if "." not in filename:
                raise HTTPException(422, "Proof filename must include an image extension")
            file_id, extension = filename.rsplit(".", 1)
            if extension.lower() not in {"jpg", "jpeg", "png", "webp"}:
                raise HTTPException(422, "Unsupported proof image type")
            try:
                UUID(file_id)
            except ValueError as exc:
                raise HTTPException(422, "Proof filename must use a UUID") from exc

            if row["proof_object_path"] and row["proof_object_path"] != body.object_path:
                raise HTTPException(409, "A proof image is already attached to this transfer")
            exists = await db.execute(text("""
                select exists (
                  select 1 from storage.objects
                  where bucket_id = 'bank-transfer-proofs' and name = :object_path
                )
            """), {"object_path": body.object_path})
            if not exists.scalar():
                raise HTTPException(404, "Uploaded proof image was not found in private storage")

            await db.execute(text("""
                update public.bank_transfer_submissions
                set proof_object_path = :object_path, updated_at = now()
                where id = :id and payer_user_id = :payer_id
            """), {"object_path": body.object_path, "id": str(submission_id), "payer_id": payer_id})
            await db.commit()
            return {"id": str(submission_id), "proof_attached": True}
        except HTTPException:
            await db.rollback()
            raise
        except Exception as exc:
            await db.rollback()
            raise HTTPException(503, "Unable to attach proof image") from exc

    @router.get("/payments/operator/bank-transfers")
    async def list_operator_bank_transfers(
        principal: Any = Depends(operator_dependency),
        db: AsyncSession = Depends(get_db_session),
        status_filter: str = Query(default="pending", alias="status", pattern=r"^(pending|approved|rejected|all)$"),
        limit: int = Query(default=50, ge=1, le=100),
    ) -> dict[str, Any]:
        operator_id = user_id_getter(principal)
        roles = principal.get("roles", []) if isinstance(principal, dict) else getattr(principal, "roles", [])
        is_admin = "admin" in roles
        result = await db.execute(text("""
            select s.id::text as id, s.booking_id::text as booking_id,
                   s.transfer_reference, s.sender_name, s.sender_bank_name, s.sender_account_last4,
                   s.declared_amount_minor, s.currency, s.status, s.review_note,
                   s.created_at, s.reviewed_at, s.proof_object_path, p.full_name as passenger_name,
                   b.status::text as booking_status, t.departure_at,
                   origin_city.name as origin_city, destination_city.name as destination_city,
                   ts.seat_code
            from public.bank_transfer_submissions s
            join public.payments pay on pay.id = s.payment_id
            join public.bookings b on b.id = s.booking_id
            join public.bus_trips t on t.id = b.trip_id
            join public.vehicles v on v.id = t.vehicle_id
            join public.operators op on op.id = v.operator_id
            join public.profiles p on p.id = s.payer_user_id
            left join public.trip_seats ts on ts.id = b.seat_id
            join public.routes r on r.id = t.route_id
            join public.stations os on os.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = os.city_id
            join public.stations ds on ds.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = ds.city_id
            where (:is_admin or op.owner_user_id = :operator_id)
              and (:status_filter = 'all' or s.status = :status_filter)
            order by case s.status when 'pending' then 0 else 1 end, s.created_at desc
            limit :limit
        """), {"operator_id": str(operator_id), "is_admin": is_admin, "status_filter": status_filter, "limit": limit})
        return {"items": [dict(row) for row in result.mappings().all()]}

    @router.patch("/payments/operator/bank-transfers/{submission_id}")
    async def review_operator_bank_transfer(
        submission_id: UUID,
        body: BankTransferDecisionBody,
        principal: Any = Depends(operator_dependency),
        db: AsyncSession = Depends(get_db_session),
    ) -> dict[str, Any]:
        operator_id = user_id_getter(principal)
        roles = principal.get("roles", []) if isinstance(principal, dict) else getattr(principal, "roles", [])
        is_admin = "admin" in roles
        review_stage = "load_submission_references"
        try:
            # Discover immutable foreign keys without locks, then acquire rows
            # in the shared ticket -> booking -> payment -> submission order.
            refs_result = await db.execute(text("""
                select payment_id::text as payment_id, booking_id::text as booking_id
                from public.bank_transfer_submissions
                where id = :id
            """), {"id": str(submission_id)})
            refs = refs_result.mappings().first()
            if not refs:
                raise HTTPException(404, "Bank transfer submission not found for your operator")

            review_stage = "lock_existing_ticket"
            await db.execute(text("""
                select id from public.tickets where booking_id = :booking_id for update
            """), {"booking_id": refs["booking_id"]})
            review_stage = "lock_booking"
            await db.execute(text("""
                select id from public.bookings where id = :booking_id for update
            """), {"booking_id": refs["booking_id"]})
            review_stage = "lock_payment"
            await db.execute(text("""
                select id from public.payments where id = :payment_id for update
            """), {"payment_id": refs["payment_id"]})
            review_stage = "lock_submission"
            await db.execute(text("""
                select id from public.bank_transfer_submissions where id = :id for update
            """), {"id": str(submission_id)})

            # Re-read state after all locks are held; never decide from the hint.
            review_stage = "reload_review_state"
            result = await db.execute(text("""
                select s.id::text as id, s.payment_id::text as payment_id,
                       s.booking_id::text as booking_id, s.status as submission_status,
                       s.declared_amount_minor, s.currency, s.expires_at,
                       pay.status::text as payment_status, pay.amount_minor as payment_amount,
                       pay.currency as payment_currency,
                       b.status::text as booking_status, b.created_at,
                       t.status::text as trip_status, t.departure_at,
                       op.owner_user_id::text as operator_owner
                from public.bank_transfer_submissions s
                join public.payments pay on pay.id = s.payment_id
                join public.bookings b on b.id = s.booking_id
                join public.bus_trips t on t.id = b.trip_id
                join public.vehicles v on v.id = t.vehicle_id
                join public.operators op on op.id = v.operator_id
                where s.id = :id
            """), {"id": str(submission_id)})
            row = result.mappings().first()
            if not row or (row["operator_owner"] != str(operator_id) and not is_admin):
                raise HTTPException(404, "Bank transfer submission not found for your operator")
            if row["submission_status"] != "pending" or row["payment_status"] != "pending":
                raise HTTPException(409, "This bank transfer has already been reviewed")
            if body.decision == "approved":
                if row["declared_amount_minor"] != row["payment_amount"] or row["currency"] != row["payment_currency"]:
                    raise HTTPException(409, "Submitted transfer amount does not match the booking")
                if row["booking_status"] != "pending" or row["expires_at"] is None or row["expires_at"] <= datetime.now(timezone.utc):
                    raise HTTPException(409, "Bank-transfer review window expired; do not confirm this transfer as a ticket")
                if row["trip_status"] not in {"scheduled", "boarding"} or row["departure_at"] <= datetime.now(timezone.utc):
                    raise HTTPException(409, "Trip is no longer accepting payment")
                review_stage = "mark_payment_succeeded"
                await db.execute(text("""
                    update public.payments set status = 'succeeded', updated_at = now()
                    where id = :payment_id and status::text = 'pending'
                """), {"payment_id": row["payment_id"]})
                review_stage = "confirm_booking"
                await db.execute(text("""
                    update public.bookings set status = 'confirmed', updated_at = now()
                    where id = :booking_id and status::text = 'pending'
                """), {"booking_id": row["booking_id"]})
                review_stage = "issue_ticket"
                await issue_ticket_for_confirmed_booking(
                    db, booking_id=row["booking_id"], signing_secret=settings.ticket_signing_secret
                )
            else:
                review_stage = "mark_payment_failed"
                await db.execute(text("""
                    update public.payments set status = 'failed', updated_at = now()
                    where id = :payment_id and status::text = 'pending'
                """), {"payment_id": row["payment_id"]})
            await db.execute(text("""
                update public.bank_transfer_submissions
                set status = :decision, review_note = :note, reviewed_by = :reviewer,
                    reviewed_at = now(), updated_at = now()
                where id = :id and status = 'pending'
            """), {"decision": body.decision, "note": body.review_note.strip(),
                   "reviewer": str(operator_id), "id": str(submission_id)})
            review_stage = "write_audit_log"
            await db.execute(text("""
                insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
                values (:actor, 'bank_transfer.reviewed', 'bank_transfer_submission', :id,
                        jsonb_build_object('decision', cast(:decision as text), 'review_note', cast(:note as text)))
            """), {"actor": str(operator_id), "id": str(submission_id),
                   "decision": body.decision, "note": body.review_note.strip()})
            review_stage = "commit_review_transaction"
            await db.commit()
            return {"id": str(submission_id), "status": body.decision,
                    "ticket_issued": body.decision == "approved"}
        except HTTPException:
            await db.rollback()
            raise
        except Exception as exc:
            logger.exception(
                "Bank-transfer review failed: stage=%s submission_id=%s decision=%s error_type=%s",
                review_stage, str(submission_id), body.decision, type(exc).__name__,
            )
            await db.rollback()
            raise HTTPException(503, "Unable to review bank transfer") from exc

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
                retry_action = _payment_attempt_retry_action(
                    str(payment["status"]), payment["checkout_url"]
                )
                if retry_action == "return_existing":
                    await db.commit()
                    response.status_code = status.HTTP_200_OK
                    return _safe_payment(payment)
                if retry_action == "reject_terminal":
                    raise HTTPException(
                        status_code=409,
                        detail={
                            "code": "payment_attempt_terminal",
                            "payment_id": payment["id"],
                            "payment_status": str(payment["status"]),
                        },
                    )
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
            update_result = await db.execute(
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
            if update_result.rowcount != 1:
                raise HTTPException(
                    status_code=409,
                    detail={"code": "payment_attempt_state_changed", "payment_id": payment_id},
                )
            await db.commit()
        except HTTPException:
            await db.rollback()
            raise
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
                        select id::text as id, processing_status, provider_reference,
                               event_type, payload_sha256
                        from public.payment_webhook_events
                        where provider = :provider and provider_event_id = :event_id
                        for update
                    """),
                    {"provider": provider_code, "event_id": event.provider_event_id},
                )
                prior = existing.mappings().first()
                if not prior:
                    await db.rollback()
                    raise HTTPException(503, "Webhook event record could not be recovered")
                # A provider event ID is immutable. Reuse with a different reference,
                # type, or body digest must not be treated as a harmless retry.
                if (
                    prior["provider_reference"] != event.provider_reference
                    or prior["event_type"] != event.event_type
                    or prior["payload_sha256"] != digest
                ):
                    await db.rollback()
                    raise HTTPException(409, "Provider event ID was reused with different content")
                if prior["processing_status"] == "processed":
                    await db.commit()
                    return {"accepted": True}
                event_id = prior["id"]
            await db.commit()
        except HTTPException:
            await db.rollback()
            raise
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

            # Keep the global ticket -> booking -> payment lock order used by
            # boarding and refund reconciliation. The first payment read is
            # intentionally unlocked: it only discovers the immutable booking_id.
            payment_lookup = await db.execute(
                text("""
                    select id::text as id, booking_id::text as booking_id
                    from public.payments
                    where provider = :provider and provider_reference = :reference
                """),
                {"provider": provider_code, "reference": event.provider_reference},
            )
            payment_hint = payment_lookup.mappings().first()
            if not payment_hint:
                await _mark_event(db, event_id, "ignored", "payment_reference_not_found")
                return {"accepted": True}

            # Lock an existing ticket first when one has already been issued.
            # A missing ticket is valid for a first-time successful payment.
            await db.execute(
                text("select id from public.tickets where booking_id = :booking_id for update"),
                {"booking_id": payment_hint["booking_id"]},
            )
            booking_result = await db.execute(
                text("""
                    select id::text as id, status::text as status, created_at
                    from public.bookings where id = :booking_id for update
                """),
                {"booking_id": payment_hint["booking_id"]},
            )
            booking = booking_result.mappings().first()

            # Re-read and lock the payment only after its booking lock is held.
            payment_result = await db.execute(
                text("""
                    select id::text as id, booking_id::text as booking_id,
                           amount_minor, currency, status::text as status, expires_at
                    from public.payments
                    where provider = :provider and provider_reference = :reference
                    for update
                """),
                {"provider": provider_code, "reference": event.provider_reference},
            )
            payment = payment_result.mappings().first()
            if not payment or payment["booking_id"] != payment_hint["booking_id"]:
                await _mark_event(db, event_id, "ignored", "payment_reference_not_found")
                return {"accepted": True}
            if int(payment["amount_minor"]) != int(verified.amount_minor) or payment["currency"] != verified.currency:
                await _mark_event(db, event_id, "failed", "amount_or_currency_mismatch")
                return {"accepted": True}
            if payment["status"] == "succeeded":
                booking_status = booking["status"] if booking else None
                if booking_status == "confirmed":
                    await issue_ticket_for_confirmed_booking(
                        db, booking_id=payment["booking_id"],
                        signing_secret=settings.ticket_signing_secret,
                    )
                reconciliation_code = _successful_payment_reconciliation_code(booking_status)
                await _mark_event(db, event_id, "processed", reconciliation_code)
                return {"accepted": True}

            # Never resurrect a failed/cancelled/refunded payment from a late callback.
            # Record the verified provider success for manual reconciliation instead.
            if not _payment_state_can_be_confirmed(payment["status"]):
                await _mark_event(db, event_id, "failed", "payment_state_not_eligible_for_confirmation")
                return {"accepted": True}

            await db.execute(
                text("""
                    update public.payments
                    set status = 'succeeded', updated_at = now()
                    where id = :payment_id
                """),
                {"payment_id": payment["id"]},
            )
            late_success = _payment_success_requires_reconciliation(
                booking_status=booking["status"] if booking else None,
                booking_created_at=booking["created_at"] if booking else None,
                payment_expires_at=payment["expires_at"],
                now=datetime.now(timezone.utc),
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
            await db.rollback()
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
