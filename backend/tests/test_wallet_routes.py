from datetime import datetime, timezone

import pytest

from app.api.v1.routes import wallet


class Result:
    def __init__(self, row=None, scalar_value=None, rows=None):
        self.row = row
        self.scalar_value = scalar_value
        self.rows = rows or []

    def mappings(self):
        return self

    def first(self):
        return self.row

    def scalar_one(self):
        return self.scalar_value

    def all(self):
        return self.rows


class WalletSession:
    def __init__(self, balance=0, entries=None):
        self.balance = balance
        self.entries = entries or []
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        sql = str(statement).lower()
        self.calls.append((sql, params or {}))
        if "insert into public.wallet_accounts" in sql:
            return Result()
        if "from public.wallet_accounts" in sql:
            return Result({"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "currency": "ETB"})
        if "from public.wallet_entries" in sql and "sum(" in sql:
            return Result(scalar_value=self.balance)
        if "from public.wallet_entries e" in sql:
            return Result(rows=self.entries)
        if "from public.wallet_deposit_requests" in sql:
            return Result(rows=[])
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_wallet_returns_ledger_balance_and_configured_bank_instructions(monkeypatch):
    monkeypatch.setattr(wallet.settings, 'bank_transfer_submissions_enabled', True)
    monkeypatch.setattr(wallet.settings, 'bank_transfer_bank_name', 'Commercial Bank of Ethiopia')
    monkeypatch.setattr(wallet.settings, 'bank_transfer_account_name', 'Ethio Bus Staging')
    monkeypatch.setattr(wallet.settings, 'bank_transfer_account_number', '0000000000000')
    created = datetime.now(timezone.utc)
    session = WalletSession(
        balance=12500,
        entries=[{
            "id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            "direction": "credit",
            "amount_minor": 12500,
            "currency": "ETB",
            "created_at": created,
            "reference_type": "manual_adjustment",
            "reference_id": "review-001",
        }],
    )

    result = await wallet.get_my_wallet(
        limit=20,
        user={"user_id": "cccccccc-cccc-cccc-cccc-cccccccccccc", "account_status": "active"},
        session=session,
    )

    assert result["balance_minor"] == 12500
    assert result["currency"] == "ETB"
    assert result["entries"][0]["direction"] == "credit"
    assert result["funding_enabled"] is True
    assert result["deposit_instructions"]["bank_name"] == "Commercial Bank of Ethiopia"
    assert result["withdrawals_enabled"] is False
    assert result["transfers_enabled"] is False
    assert result["deposits"] == []
    assert session.commits == 1
    assert session.rollbacks == 0
    assert any("on conflict (user_id, currency) do nothing" in sql for sql, _ in session.calls)
    history_query, history_params = next((sql, params) for sql, params in session.calls if "from public.wallet_entries e" in sql)
    assert "e.currency = 'etb'" in history_query
    assert history_params["account_id"] == "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"


@pytest.mark.asyncio
async def test_wallet_booking_payment_fails_before_debit_when_ticket_signing_is_unconfigured(monkeypatch):
    monkeypatch.setattr(wallet.settings, "ticket_signing_secret", "")
    session = WalletSession()

    with pytest.raises(wallet.HTTPException) as error:
        await wallet.pay_booking_from_wallet(
            booking_id="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            user={"user_id": "passenger-test"},
            session=session,
            idempotency_key="wallet-payment-test",
        )

    assert error.value.status_code == 503
    assert "Ticket issuance is not configured" in error.value.detail
    assert session.calls == []
    assert session.commits == 0


def test_wallet_route_is_mounted():
    from app.api.v1.router import api_router

    assert any(route.path == "/wallet/me" and "GET" in (route.methods or set()) for route in api_router.routes)
    assert any(route.path == "/wallet/deposits" and "POST" in (route.methods or set()) for route in api_router.routes)
    assert any(route.path == "/wallet/bookings/{booking_id}/pay" and "POST" in (route.methods or set()) for route in api_router.routes)


class DepositReviewSession:
    def __init__(self):
        self.calls = []
        self.rollbacks = 0
        self.commits = 0

    async def execute(self, statement, params=None):
        self.calls.append(str(statement).lower())
        return Result(row={
            "id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            "passenger_user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            "amount_minor": 25000,
            "currency": "ETB",
            "status": "pending",
            "proof_object_path": None,
        })

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_wallet_deposit_approval_requires_independent_bank_verification_note():
    session = DepositReviewSession()

    with pytest.raises(wallet.HTTPException) as error:
        await wallet.review_wallet_deposit(
            deposit_id="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            payload=wallet.WalletDepositReview(action="approve", review_note=""),
            reviewer={"user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd"},
            session=session,
        )

    assert error.value.status_code == 422
    assert "independent bank-statement verification" in error.value.detail
    assert session.rollbacks == 1
    assert session.commits == 0
    assert not any("insert into public.wallet_journals" in sql for sql in session.calls)
