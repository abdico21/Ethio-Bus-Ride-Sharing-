from typing import Any

from fastapi import APIRouter, Depends, HTTPException, Query
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_active_user
from app.core.db import get_session

router = APIRouter()


@router.get("/me")
async def get_my_wallet(
    limit: int = Query(default=20, ge=1, le=100),
    user: dict[str, Any] = Depends(require_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Return a read-only wallet balance and ledger history for the signed-in user."""
    try:
        await session.execute(text("""
            insert into public.wallet_accounts (user_id, currency)
            values (:user_id, 'ETB')
            on conflict (user_id, currency) do nothing
        """), {"user_id": str(user["user_id"])})

        account_result = await session.execute(text("""
            select id::text as id, currency
            from public.wallet_accounts
            where user_id = :user_id and currency = 'ETB'
        """), {"user_id": str(user["user_id"])})
        account = account_result.mappings().first()
        if account is None:
            await session.rollback()
            raise HTTPException(503, "Wallet account could not be initialized")

        balance_result = await session.execute(text("""
            select coalesce(sum(
                case when direction = 'credit' then amount_minor else -amount_minor end
            ), 0)::bigint as balance_minor
            from public.wallet_entries
            where wallet_account_id = :account_id and currency = :currency
        """), {"account_id": account["id"], "currency": account["currency"]})
        balance_minor = int(balance_result.scalar_one())

        entries_result = await session.execute(text("""
            select e.id::text as id, e.direction, e.amount_minor, e.currency, e.created_at,
                   j.reference_type, j.reference_id
            from public.wallet_entries e
            join public.wallet_journals j on j.id = e.journal_id
            where e.wallet_account_id = :account_id and e.currency = :currency
            order by e.created_at desc, e.id desc
            limit :limit
        """), {"account_id": account["id"], "currency": account["currency"], "limit": limit})
        entries = [dict(row) for row in entries_result.mappings().all()]
        await session.commit()
        return {
            "wallet_account_id": account["id"],
            "currency": account["currency"],
            "balance_minor": balance_minor,
            "entries": entries,
            "funding_enabled": False,
            "withdrawals_enabled": False,
            "transfers_enabled": False,
            "notice": "Wallet is read-only until approved funding and payout methods are configured.",
        }
    except HTTPException:
        await session.rollback()
        raise
    except SQLAlchemyError as exc:
        await session.rollback()
        raise HTTPException(503, "Wallet service is temporarily unavailable") from exc
