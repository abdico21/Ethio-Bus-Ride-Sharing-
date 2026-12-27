from datetime import datetime, timedelta, timezone
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_active_user, require_operator_owner_or_admin, require_roles
from app.core.config import settings
from app.core.db import get_session
from app.tickets.service import issue_ticket_for_confirmed_booking

router = APIRouter()


class WalletDepositCreate(BaseModel):
    sender_bank_name: str = Field(min_length=2, max_length=100)
    sender_name: str = Field(min_length=2, max_length=120)
    sender_account_last4: str = Field(pattern=r"^[0-9]{4}$")
    transfer_reference: str = Field(min_length=6, max_length=100)
    amount_minor: int = Field(gt=0, le=100_000_000)

    @field_validator("sender_bank_name", "sender_name", "transfer_reference")
    @classmethod
    def trim_text(cls, value: str) -> str:
        return value.strip()


class WalletDepositReview(BaseModel):
    action: str = Field(pattern="^(approve|reject)$")
    review_note: str | None = Field(default=None, max_length=1000)


async def _customer_wallet(session: AsyncSession, user_id: str) -> dict[str, Any]:
    await session.execute(text("""
        insert into public.wallet_accounts (user_id, currency, account_type)
        values (:user_id, 'ETB', 'customer')
        on conflict (user_id, currency) do nothing
    """), {"user_id": user_id})
    result = await session.execute(text("""
        select id::text as id, currency
        from public.wallet_accounts
        where user_id = :user_id and currency = 'ETB' and account_type = 'customer'
        for update
    """), {"user_id": user_id})
    account = result.mappings().first()
    if account is None:
        raise HTTPException(503, "Wallet account could not be initialized")
    return dict(account)


async def _system_wallet(session: AsyncSession) -> dict[str, Any]:
    await session.execute(text("""
        insert into public.wallet_accounts (user_id, currency, account_type)
        values (null, 'ETB', 'system')
        on conflict (currency) where account_type = 'system' do nothing
    """))
    result = await session.execute(text("""
        select id::text as id, currency
        from public.wallet_accounts
        where account_type = 'system' and currency = 'ETB'
        for update
    """))
    account = result.mappings().first()
    if account is None:
        raise HTTPException(503, "Wallet clearing account could not be initialized")
    return dict(account)


@router.get("/me")
async def get_my_wallet(
    limit: int = Query(default=20, ge=1, le=100),
    user: dict[str, Any] = Depends(require_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return the authenticated passenger's immutable ETB ledger balance and history."""
    try:
        account = await _customer_wallet(session, str(user["user_id"]))
        balance_result = await session.execute(text("""
            select coalesce(sum(
                case when direction = 'credit' then amount_minor else -amount_minor end
            ), 0)::bigint as balance_minor
            from public.wallet_entries
            where wallet_account_id = :account_id and currency = 'ETB'
        """), {"account_id": account["id"]})
        entries_result = await session.execute(text("""
            select e.id::text as id, e.direction, e.amount_minor, e.currency, e.created_at,
                   j.reference_type, j.reference_id
            from public.wallet_entries e
            join public.wallet_journals j on j.id = e.journal_id
            where e.wallet_account_id = :account_id and e.currency = 'ETB'
            order by e.created_at desc, e.id desc
            limit :limit
        """), {"account_id": account["id"], "limit": limit})
        deposits_result = await session.execute(text("""
            select id::text as id, sender_bank_name, sender_name, sender_account_last4,
                   transfer_reference, amount_minor, currency, status, review_note, created_at, reviewed_at
            from public.wallet_deposit_requests
            where passenger_user_id = :user_id
            order by created_at desc
            limit 20
        """), {"user_id": str(user["user_id"])})
        await session.commit()
        funding_enabled = bool(
            settings.bank_transfer_submissions_enabled
            and settings.bank_transfer_bank_name.strip()
            and settings.bank_transfer_account_name.strip()
            and settings.bank_transfer_account_number.strip()
        )
        return {
            "wallet_account_id": account["id"],
            "currency": "ETB",
            "balance_minor": int(balance_result.scalar_one()),
            "entries": [dict(row) for row in entries_result.mappings().all()],
            "deposits": [dict(row) for row in deposits_result.mappings().all()],
            "funding_enabled": funding_enabled,
            "deposit_instructions": ({
                "bank_name": settings.bank_transfer_bank_name,
                "account_name": settings.bank_transfer_account_name,
                "account_number": settings.bank_transfer_account_number,
            } if funding_enabled else None),
            "withdrawals_enabled": False,
            "transfers_enabled": False,
            "notice": (
                "Bank-transfer deposits are credited only after operator or administrator approval."
                if funding_enabled else "Wallet deposits are temporarily unavailable until receiving bank details are configured."
            ),
        }
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, "Wallet service is temporarily unavailable") from exc


@router.post("/deposits", status_code=201)
async def create_wallet_deposit(
    payload: WalletDepositCreate,
    user: dict[str, Any] = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
):
    """Create a pending bank-transfer deposit request; never credit the wallet here."""
    if not (
        settings.bank_transfer_submissions_enabled
        and settings.bank_transfer_bank_name.strip()
        and settings.bank_transfer_account_name.strip()
        and settings.bank_transfer_account_number.strip()
    ):
        raise HTTPException(503, "Wallet bank-transfer deposits are not configured")
    try:
        result = await session.execute(text("""
            insert into public.wallet_deposit_requests
              (passenger_user_id, sender_bank_name, sender_name, sender_account_last4,
               transfer_reference, amount_minor, currency)
            values
              (:user_id, :bank, :sender, :last4, :reference, :amount, 'ETB')
            returning id::text as id, status, amount_minor, currency, created_at
        """), {
            "user_id": str(user["user_id"]), "bank": payload.sender_bank_name,
            "sender": payload.sender_name, "last4": payload.sender_account_last4,
            "reference": payload.transfer_reference, "amount": payload.amount_minor,
        })
        row = dict(result.mappings().one())
        await session.commit()
        return row
    except HTTPException:
        await session.rollback()
        raise
    except IntegrityError as exc:
        await session.rollback()
        raise HTTPException(409, "This bank transfer reference has already been submitted") from exc
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, "Could not submit wallet deposit") from exc


class WalletDepositProof(BaseModel):
    proof_object_path: str = Field(min_length=1, max_length=500)


@router.patch('/deposits/{deposit_id}/proof')
async def attach_wallet_deposit_proof(
    deposit_id: UUID,
    payload: WalletDepositProof,
    user: dict[str, Any] = Depends(require_roles('passenger')),
    session: AsyncSession = Depends(get_session),
):
    expected_prefix = str(user['user_id']) + '/' + str(deposit_id) + '/'
    if not payload.proof_object_path.startswith(expected_prefix):
        raise HTTPException(422, 'Proof path must match this passenger and deposit')
    try:
        result = await session.execute(text('''
            update public.wallet_deposit_requests
            set proof_object_path = :path, updated_at = now()
            where id = :id and passenger_user_id = :user_id and status = 'pending'
            returning id::text as id, proof_object_path
        '''), {'path': payload.proof_object_path, 'id': str(deposit_id), 'user_id': str(user['user_id'])})
        row = result.mappings().first()
        if not row:
            raise HTTPException(404, 'Pending wallet deposit not found')
        await session.commit()
        return dict(row)
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, 'Could not attach deposit proof') from exc


@router.get("/deposits/pending")
async def list_pending_wallet_deposits(
    reviewer: dict[str, Any] = Depends(require_operator_owner_or_admin),
    session: AsyncSession = Depends(get_session),
    limit: int = Query(default=50, ge=1, le=100),
):
    result = await session.execute(text("""
        select d.id::text as id, d.passenger_user_id::text as passenger_user_id,
               p.full_name as passenger_name, p.phone_e164,
               d.sender_bank_name, d.sender_name, d.sender_account_last4,
               d.transfer_reference, d.amount_minor, d.currency,
               d.proof_object_path, d.created_at
        from public.wallet_deposit_requests d
        join public.profiles p on p.id = d.passenger_user_id
        where d.status = 'pending'
        order by d.created_at asc
        limit :limit
    """), {"limit": limit})
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.post("/deposits/{deposit_id}/review")
async def review_wallet_deposit(
    deposit_id: UUID,
    payload: WalletDepositReview,
    reviewer: dict[str, Any] = Depends(require_operator_owner_or_admin),
    session: AsyncSession = Depends(get_session),
):
    """Approve/reject once. Approval posts a balanced, idempotent ledger journal."""
    try:
        result = await session.execute(text("""
            select id::text as id, passenger_user_id::text as passenger_user_id,
                   amount_minor, currency, status, proof_object_path
            from public.wallet_deposit_requests
            where id = :id
            for update
        """), {"id": str(deposit_id)})
        deposit = result.mappings().first()
        if not deposit:
            raise HTTPException(404, "Wallet deposit request not found")
        if deposit["status"] != "pending":
            if deposit["status"] == ("approved" if payload.action == "approve" else "rejected"):
                await session.commit()
                return {"id": str(deposit_id), "status": deposit["status"], "replayed": True}
            raise HTTPException(409, "Wallet deposit has already been reviewed")

        if payload.action == "approve":
            if not deposit["proof_object_path"]:
                raise HTTPException(
                    409,
                    "A transfer receipt must be attached before wallet credit can be approved",
                )
            if not payload.review_note or len(payload.review_note.strip()) < 8:
                raise HTTPException(
                    422,
                    "Record the independent bank-statement verification in the review note",
                )
            customer = await _customer_wallet(session, deposit["passenger_user_id"])
            clearing = await _system_wallet(session)
            journal = await session.execute(text("""
                insert into public.wallet_journals
                  (reference_type, reference_id, idempotency_key)
                values ('wallet_deposit', :reference_id, :key)
                on conflict (idempotency_key) do nothing
                returning id::text
            """), {"reference_id": str(deposit_id), "key": f"wallet-deposit:{deposit_id}"})
            journal_id = journal.scalar_one_or_none()
            if journal_id is None:
                raise HTTPException(409, "Deposit ledger journal already exists; reconcile before retrying")
            await session.execute(text("""
                insert into public.wallet_entries
                  (journal_id, wallet_account_id, direction, amount_minor, currency)
                values
                  (:journal_id, :clearing_id, 'debit', :amount, :currency),
                  (:journal_id, :customer_id, 'credit', :amount, :currency)
            """), {
                "journal_id": journal_id, "clearing_id": clearing["id"],
                "customer_id": customer["id"], "amount": int(deposit["amount_minor"]),
                "currency": deposit["currency"],
            })

        updated = await session.execute(text("""
            update public.wallet_deposit_requests
            set status = :status, review_note = :note,
                reviewed_by = :reviewer, reviewed_at = now(), updated_at = now()
            where id = :id and status = 'pending'
            returning id::text as id, status, amount_minor, currency, reviewed_at
        """), {
            "status": "approved" if payload.action == "approve" else "rejected",
            "note": payload.review_note, "reviewer": str(reviewer["user_id"]),
            "id": str(deposit_id),
        })
        row = updated.mappings().one()
        await session.execute(text("""
            insert into public.audit_logs
              (actor_user_id, action, resource_type, resource_id, metadata)
            values (:actor, :action, 'wallet_deposit', :id, cast(:metadata as jsonb))
        """), {
            "actor": str(reviewer["user_id"]),
            "action": f"wallet_deposit.{row['status']}",
            "id": str(deposit_id),
            "metadata": __import__("json").dumps({"amount_minor": int(deposit["amount_minor"]), "currency": deposit["currency"]}),
        })
        await session.commit()
        return dict(row)
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, "Could not review wallet deposit") from exc


@router.post("/bookings/{booking_id}/pay")
async def pay_booking_from_wallet(
    booking_id: UUID,
    user: dict[str, Any] = Depends(require_roles("passenger")),
    session: AsyncSession = Depends(get_session),
    idempotency_key: str = Header(alias="Idempotency-Key", min_length=8, max_length=128),
):
    """Atomically debit wallet, confirm the owned booking, and issue its signed ticket."""
    if len((settings.ticket_signing_secret or "").encode("utf-8")) < 32:
        raise HTTPException(
            503,
            "Ticket issuance is not configured; wallet payment is temporarily unavailable.",
        )
    try:
        booking_result = await session.execute(text("""
            select b.id::text as id, b.passenger_user_id::text as passenger_user_id,
                   b.status::text as status, b.amount_minor, b.currency, b.created_at,
                   t.status::text as trip_status, t.departure_at
            from public.bookings b
            join public.bus_trips t on t.id = b.trip_id
            where b.id = :booking_id and b.passenger_user_id = :user_id
            for update of b, t
        """), {"booking_id": str(booking_id), "user_id": str(user["user_id"])})
        booking = booking_result.mappings().first()
        if not booking:
            raise HTTPException(404, "Booking not found")
        if booking["status"] == "confirmed":
            prior_payment = await session.execute(text("""
                select id::text from public.wallet_journals
                where reference_type = 'booking_payment' and reference_id = :booking_id
                limit 1
            """), {"booking_id": str(booking_id)})
            if prior_payment.scalar_one_or_none():
                ticket = await issue_ticket_for_confirmed_booking(
                    session, booking_id=str(booking_id),
                    signing_secret=settings.ticket_signing_secret,
                )
                await session.commit()
                return {"booking_id": str(booking_id), "status": "confirmed", "ticket_id": ticket["id"], "replayed": True}

        journal_key = f"wallet-booking:{booking_id}:{idempotency_key}"
        existing = await session.execute(text("""
            select id::text from public.wallet_journals
            where idempotency_key = :key
        """), {"key": journal_key})
        if existing.scalar_one_or_none():
            if booking["status"] == "confirmed":
                ticket = await issue_ticket_for_confirmed_booking(
                    session, booking_id=str(booking_id),
                    signing_secret=settings.ticket_signing_secret,
                )
                await session.commit()
                return {"booking_id": str(booking_id), "status": "confirmed", "ticket_id": ticket["id"], "replayed": True}
            raise HTTPException(409, "Wallet payment exists but booking needs reconciliation")
        if booking["status"] != "pending":
            raise HTTPException(409, "Only pending bookings can be paid from the wallet")
        if booking["trip_status"] not in {"scheduled", "boarding"}:
            raise HTTPException(409, "This trip is no longer accepting payment")
        if booking["departure_at"] <= datetime.now(timezone.utc):
            raise HTTPException(409, "This trip has already departed")
        if booking["created_at"] <= datetime.now(timezone.utc) - timedelta(minutes=10):
            raise HTTPException(409, "The seat hold expired; create a new booking")
        active_payment = await session.execute(text("""
            select exists (
              select 1 from public.payments p
              where p.booking_id = :booking_id
                and p.status::text in ('initiated', 'pending', 'succeeded')
            )
        """), {"booking_id": str(booking_id)})
        if active_payment.scalar():
            raise HTTPException(409, "Another payment is in progress or already succeeded for this booking")
        if booking["currency"] != "ETB":
            raise HTTPException(409, "Wallet payments currently support ETB bookings only")

        customer = await _customer_wallet(session, str(user["user_id"]))
        clearing = await _system_wallet(session)
        balance_result = await session.execute(text("""
            select coalesce(sum(case when direction = 'credit' then amount_minor else -amount_minor end), 0)::bigint
            from public.wallet_entries where wallet_account_id = :account_id and currency = 'ETB'
        """), {"account_id": customer["id"]})
        balance = int(balance_result.scalar_one())
        amount = int(booking["amount_minor"])
        if amount <= 0 or balance < amount:
            raise HTTPException(409, "Insufficient wallet balance")

        journal = await session.execute(text("""
            insert into public.wallet_journals
              (reference_type, reference_id, idempotency_key)
            values ('booking_payment', :reference_id, :key)
            returning id::text
        """), {"reference_id": str(booking_id), "key": journal_key})
        journal_id = journal.scalar_one()
        await session.execute(text("""
            insert into public.wallet_entries
              (journal_id, wallet_account_id, direction, amount_minor, currency)
            values
              (:journal_id, :customer_id, 'debit', :amount, 'ETB'),
              (:journal_id, :clearing_id, 'credit', :amount, 'ETB')
        """), {"journal_id": journal_id, "customer_id": customer["id"], "clearing_id": clearing["id"], "amount": amount})
        await session.execute(text("""
            update public.bookings set status = 'confirmed', updated_at = now()
            where id = :booking_id and status = 'pending'
        """), {"booking_id": str(booking_id)})
        ticket = await issue_ticket_for_confirmed_booking(
            session, booking_id=str(booking_id),
            signing_secret=settings.ticket_signing_secret,
        )
        await session.commit()
        return {"booking_id": str(booking_id), "status": "confirmed", "ticket_id": ticket["id"], "amount_minor": amount, "currency": "ETB"}
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, "Wallet booking payment failed") from exc
    except ValueError as exc:
        await session.rollback()
        raise HTTPException(503, "Ticket signing is not configured; wallet payment was not committed") from exc
