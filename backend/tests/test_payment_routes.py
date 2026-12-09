from app.api.v1.router import api_router
from app.payments.registry import PaymentProviderRegistry


def test_payment_endpoints_are_mounted():
    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/bookings/{booking_id}/payments", ("POST",)) in routes
    assert ("/payments/{payment_id}", ("GET",)) in routes
    assert ("/payments/providers", ("GET",)) in routes
    assert ("/payments/methods", ("GET",)) in routes
    assert ("/payments/bank-transfer-submissions", ("POST",)) in routes
    assert ("/payments/bank-transfer-submissions/{submission_id}/proof", ("POST",)) in routes
    assert ("/payments/operator/bank-transfers", ("GET",)) in routes
    assert ("/payments/operator/bank-transfers/{submission_id}", ("PATCH",)) in routes
    assert ("/payments/webhooks/{provider}", ("POST",)) in routes
    assert ("/tickets/me", ("GET",)) in routes
    assert ("/tickets/{ticket_id}", ("GET",)) in routes
    assert ("/tickets/scan", ("POST",)) in routes


def test_payment_provider_registry_fails_closed_without_explicit_configuration():
    registry = PaymentProviderRegistry()
    assert registry.get("telebirr") is None
    assert registry.expected_merchant_account("telebirr") is None
    assert registry.configured_names() == ()


def test_merchant_account_binding_is_provider_specific():
    registry = PaymentProviderRegistry(
        providers={},
        expected_merchant_accounts={"TeleBirr": "merchant-123", "chapa": "  "},
    )
    assert registry.expected_merchant_account("telebirr") == "merchant-123"
    assert registry.expected_merchant_account("chapa") is None



def test_payment_method_catalog_keeps_all_unconfigured_methods_disabled():
    import asyncio

    from app.payments.router import create_payment_router

    class Principal:
        user_id = "passenger-test"

    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    route = next(route for route in router.routes if route.path == "/payments/methods")
    result = asyncio.run(route.endpoint(Principal()))

    methods = {item["code"]: item for item in result["items"]}
    assert set(methods) == {"bank_transfer", "telebirr", "chapa", "awash_bank_pro", "cbe_birr"}
    assert all(item["enabled"] is False for item in methods.values())
    assert result["payments_enabled"] is False
    assert result["live_payments_enabled"] is False


def test_bank_transfer_submission_is_disabled_without_receiving_account_setup():
    from app.core.config import settings

    assert settings.bank_transfer_submissions_enabled is False
    assert not settings.bank_transfer_bank_name.strip()
    assert not settings.bank_transfer_account_name.strip()
    assert not settings.bank_transfer_account_number.strip()


def test_bank_transfer_idempotent_retry_requires_exact_same_request():
    from uuid import UUID

    from app.payments.router import BankTransferSubmissionBody, _bank_transfer_retry_matches

    body = BankTransferSubmissionBody(
        booking_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        transfer_reference="TXN-20261209-001",
        sender_name="Test Passenger",
        sender_account_last4="1234",
    )
    prior = {
        "provider": "bank_transfer",
        "submission_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        "transfer_reference": "TXN-20261209-001",
        "sender_name": "Test Passenger",
        "sender_account_last4": "1234",
    }

    assert _bank_transfer_retry_matches(prior, body) is True
    assert _bank_transfer_retry_matches({**prior, "sender_account_last4": "9999"}, body) is False
    assert _bank_transfer_retry_matches({**prior, "booking_id": "cccccccc-cccc-cccc-cccc-cccccccccccc"}, body) is False
    assert _bank_transfer_retry_matches({**prior, "provider": "chapa"}, body) is False
    assert _bank_transfer_retry_matches({**prior, "submission_id": None}, body) is False


def test_concurrent_exact_bank_transfer_retry_returns_committed_submission(monkeypatch):
    import asyncio
    from datetime import datetime, timedelta, timezone
    from uuid import UUID

    from sqlalchemy.exc import IntegrityError

    from app.core.config import settings
    from app.payments.router import BankTransferSubmissionBody, create_payment_router

    monkeypatch.setattr(settings, "bank_transfer_submissions_enabled", True)
    monkeypatch.setattr(settings, "bank_transfer_bank_name", "Test Bank")
    monkeypatch.setattr(settings, "bank_transfer_account_name", "Test Operator")
    monkeypatch.setattr(settings, "bank_transfer_account_number", "1234567890")

    booking_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    submission_id = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    payment_id = "cccccccc-cccc-cccc-cccc-cccccccccccc"
    now = datetime.now(timezone.utc)

    class Result:
        def __init__(self, row=None):
            self.row = row

        def mappings(self):
            return self

        def first(self):
            return self.row

    class Principal:
        user_id = "passenger-test"

    class ConcurrentRetrySession:
        def __init__(self):
            self.prior_reads = 0
            self.commits = 0
            self.rollbacks = 0

        async def execute(self, statement, params=None):
            sql = str(statement)
            if "left join public.bank_transfer_submissions s" in sql:
                self.prior_reads += 1
                if self.prior_reads == 1:
                    return Result()
                return Result({
                    "payment_id": payment_id,
                    "provider": "bank_transfer",
                    "booking_id": str(booking_id),
                    "submission_id": submission_id,
                    "operator_id": "operator-test",
                    "status": "pending",
                    "transfer_reference": "TXN-20261209-001",
                    "sender_name": "Test Passenger",
                    "sender_account_last4": "1234",
                    "declared_amount_minor": 25000,
                    "currency": "ETB",
                    "created_at": now,
                })
            if "from public.bookings b" in sql:
                return Result({
                    "booking_id": str(booking_id),
                    "payer_id": "passenger-test",
                    "booking_status": "pending",
                    "amount_minor": 25000,
                    "currency": "ETB",
                    "created_at": now,
                    "trip_id": "trip-test",
                    "trip_status": "scheduled",
                    "departure_at": now + timedelta(hours=4),
                    "operator_id": "operator-test",
                })
            if "from public.bank_transfer_submissions" in sql and "where booking_id" in sql:
                return Result()
            if "insert into public.payments" in sql:
                raise IntegrityError("insert payment", {}, Exception("concurrent unique key"))
            raise AssertionError(f"Unexpected SQL in test: {sql}")

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = ConcurrentRetrySession()
    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    endpoint = next(
        route.endpoint for route in router.routes
        if route.path == "/payments/bank-transfer-submissions"
    )
    body = BankTransferSubmissionBody(
        booking_id=booking_id,
        transfer_reference="TXN-20261209-001",
        sender_name="Test Passenger",
        sender_account_last4="1234",
    )

    result = asyncio.run(endpoint(body, "retry-key-2026-001", Principal(), session))

    assert result["id"] == submission_id
    assert result["payment_id"] == payment_id
    assert result["status"] == "pending"
    assert session.prior_reads == 2
    assert session.rollbacks == 1
    assert session.commits == 1
