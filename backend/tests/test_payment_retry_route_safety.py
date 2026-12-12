from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest
from fastapi import HTTPException, Response

from app.payments.contracts import CheckoutSession
from app.payments.registry import PaymentProviderRegistry
from app.payments.router import PaymentCreateBody, create_payment_router


BOOKING_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
PAYMENT_ID = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
PASSENGER_ID = "cccccccc-cccc-cccc-cccc-cccccccccccc"


class FakeResult:
    def __init__(self, row=None, *, rowcount=None, scalar=None):
        self.row = row
        self.rowcount = rowcount
        self.scalar = scalar

    def mappings(self):
        return self

    def first(self):
        return self.row

    def scalar_one(self):
        return self.scalar


class FakePaymentSession:
    def __init__(self, *, payment, update_rowcount=None):
        self.payment = payment
        self.update_rowcount = update_rowcount
        self.commits = 0
        self.rollbacks = 0
        self.statements = []

    async def execute(self, statement, params=None):
        sql = str(statement)
        self.statements.append(sql)
        if "from public.bookings b" in sql:
            now = datetime.now(timezone.utc)
            return FakeResult({
                "id": str(BOOKING_ID),
                "passenger_user_id": PASSENGER_ID,
                "trip_id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
                "booking_status": "pending",
                "amount_minor": 25000,
                "currency": "ETB",
                "created_at": now - timedelta(minutes=1),
                "trip_status": "scheduled",
                "departure_at": now + timedelta(hours=3),
            })
        if "from public.payments" in sql and "idempotency_key" in sql:
            return FakeResult(self.payment)
        if "update public.payments" in sql:
            return FakeResult(rowcount=self.update_rowcount)
        raise AssertionError(f"Unexpected SQL in test: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


class SpyProvider:
    def __init__(self):
        self.calls = 0

    async def create_checkout(self, **kwargs):
        self.calls += 1
        return CheckoutSession(
            provider_reference="provider-reference",
            checkout_url="https://checkout.example/session",
            expires_at=datetime.now(timezone.utc) + timedelta(minutes=10),
        )


class Principal:
    user_id = PASSENGER_ID


def build_endpoint(session, provider):
    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(providers={"test_provider": provider}),
    )
    return next(
        route.endpoint for route in router.routes
        if route.path == "/bookings/{booking_id}/payments"
    )


@pytest.mark.asyncio
@pytest.mark.parametrize("terminal_status", [
    "failed", "cancelled", "refunded", "expired", "rejected", "unknown",
])
async def test_terminal_payment_retry_returns_409_without_calling_provider(terminal_status):
    payment = {
        "id": PAYMENT_ID,
        "booking_id": str(BOOKING_ID),
        "provider": "test_provider",
        "status": terminal_status,
        "amount_minor": 25000,
        "currency": "ETB",
        "provider_reference": None,
        "checkout_url": None,
        "expires_at": None,
    }
    session = FakePaymentSession(payment=payment)
    provider = SpyProvider()
    endpoint = build_endpoint(session, provider)

    with pytest.raises(HTTPException) as error:
        await endpoint(
            BOOKING_ID,
            PaymentCreateBody(provider="test_provider"),
            Response(),
            "retry-key-2026-001",
            Principal(),
            session,
        )

    assert error.value.status_code == 409
    assert error.value.detail["code"] == "payment_attempt_terminal"
    assert error.value.detail["payment_status"] == terminal_status
    assert provider.calls == 0
    assert session.commits == 0
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_conditional_payment_update_conflict_rolls_back_after_provider_checkout():
    payment = {
        "id": PAYMENT_ID,
        "booking_id": str(BOOKING_ID),
        "provider": "test_provider",
        "status": "initiated",
        "amount_minor": 25000,
        "currency": "ETB",
        "provider_reference": None,
        "checkout_url": None,
        "expires_at": None,
    }
    session = FakePaymentSession(payment=payment, update_rowcount=0)
    provider = SpyProvider()
    endpoint = build_endpoint(session, provider)

    with pytest.raises(HTTPException) as error:
        await endpoint(
            BOOKING_ID,
            PaymentCreateBody(provider="test_provider"),
            Response(),
            "retry-key-2026-002",
            Principal(),
            session,
        )

    assert error.value.status_code == 409
    assert error.value.detail["code"] == "payment_attempt_state_changed"
    assert provider.calls == 1
    assert session.commits == 1
    assert session.rollbacks == 1
