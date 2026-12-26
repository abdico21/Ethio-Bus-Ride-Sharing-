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


def test_admin_can_list_bank_transfers_across_operator_accounts():
    import asyncio

    from app.payments.router import create_payment_router

    class AdminPrincipal:
        user_id = "admin-test"
        roles = ["admin"]

    class Result:
        def mappings(self):
            return self

        def all(self):
            return []

    class Session:
        async def execute(self, statement, params=None):
            assert params["is_admin"] is True
            assert params["operator_id"] == "admin-test"
            return Result()

    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: AdminPrincipal(),
        require_operator=lambda: AdminPrincipal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    endpoint = next(
        route.endpoint for route in router.routes
        if route.path == "/payments/operator/bank-transfers"
    )

    result = asyncio.run(endpoint(AdminPrincipal(), Session(), "pending", 50))
    assert result == {"items": []}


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
    assert set(methods) == {"bank_transfer", "telebirr", "awash_bank_pro", "cbe_birr"}
    assert all(item["enabled"] is False for item in methods.values())
    assert result["payments_enabled"] is False
    assert result["live_payments_enabled"] is False


def test_bank_transfer_readiness_requires_ticket_signing_secret(monkeypatch):
    import asyncio

    from app.core.config import settings
    from app.payments.router import create_payment_router

    monkeypatch.setattr(settings, "bank_transfer_submissions_enabled", True)
    monkeypatch.setattr(settings, "bank_transfer_bank_name", "Test Bank")
    monkeypatch.setattr(settings, "bank_transfer_account_name", "Test Account")
    monkeypatch.setattr(settings, "bank_transfer_account_number", "1234567890")
    monkeypatch.setattr(settings, "ticket_signing_secret", "")

    class Principal:
        user_id = "passenger-test"
        roles = ["passenger"]

    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    route = next(route for route in router.routes if route.path == "/payments/methods")
    result = asyncio.run(route.endpoint(Principal()))
    methods = {item["code"]: item for item in result["items"]}

    assert methods["bank_transfer"]["enabled"] is False
    assert result["payments_enabled"] is False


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
        sender_bank_name="Commercial Bank of Ethiopia",
        sender_account_last4="1234",
    )
    prior = {
        "provider": "bank_transfer",
        "submission_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        "transfer_reference": "TXN-20261209-001",
        "sender_name": "Test Passenger",
        "sender_bank_name": "Commercial Bank of Ethiopia",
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
    monkeypatch.setattr(settings, "ticket_signing_secret", "staging-test-ticket-signing-secret-32-bytes")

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
                    "sender_bank_name": "Commercial Bank of Ethiopia",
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
        sender_bank_name="Commercial Bank of Ethiopia",
        sender_account_last4="1234",
    )

    result = asyncio.run(endpoint(body, "retry-key-2026-001", Principal(), session))

    assert result["id"] == submission_id
    assert result["payment_id"] == payment_id
    assert result["status"] == "pending"
    assert session.prior_reads == 2
    assert session.rollbacks == 1
    assert session.commits == 1


def test_operator_bank_transfer_review_locks_ticket_booking_payment_submission_in_order():
    import asyncio
    from datetime import datetime, timedelta, timezone
    from uuid import UUID

    from app.payments.router import BankTransferDecisionBody, create_payment_router

    submission_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    booking_id = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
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
        user_id = "operator-test"

    class RecordingSession:
        def __init__(self):
            self.statements = []
            self.commits = 0
            self.rollbacks = 0

        async def execute(self, statement, params=None):
            sql = str(statement)
            self.statements.append(sql)
            if "select payment_id::text as payment_id" in sql:
                return Result({"payment_id": payment_id, "booking_id": booking_id})
            if "select s.id::text as id, s.payment_id::text as payment_id" in sql:
                return Result({
                    "id": str(submission_id),
                    "payment_id": payment_id,
                    "booking_id": booking_id,
                    "submission_status": "pending",
                    "declared_amount_minor": 25000,
                    "currency": "ETB",
                    "expires_at": now + timedelta(hours=1),
                    "payment_status": "pending",
                    "payment_amount": 25000,
                    "payment_currency": "ETB",
                    "booking_status": "pending",
                    "created_at": now,
                    "trip_status": "scheduled",
                    "departure_at": now + timedelta(hours=4),
                    "operator_owner": "operator-test",
                })
            return Result()

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = RecordingSession()
    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        require_operator=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    endpoint = next(
        route.endpoint for route in router.routes
        if route.path == "/payments/operator/bank-transfers/{submission_id}"
    )
    body = BankTransferDecisionBody(
        decision="rejected",
        review_note="Transfer proof does not match bank record",
    )

    result = asyncio.run(endpoint(submission_id, body, Principal(), session))

    assert result == {"id": str(submission_id), "status": "rejected", "ticket_issued": False}
    lock_positions = [
        next(i for i, sql in enumerate(session.statements) if marker in sql)
        for marker in (
            "from public.tickets where booking_id",
            "from public.bookings where id",
            "from public.payments where id",
            "from public.bank_transfer_submissions where id",
        )
    ]
    assert lock_positions == sorted(lock_positions)
    assert all("for update" in session.statements[i].lower() for i in lock_positions)
    assert session.commits == 1
    assert session.rollbacks == 0


def test_checkout_retry_classifier_never_retries_terminal_payment_attempts():
    from app.payments.router import _payment_attempt_retry_action

    assert _payment_attempt_retry_action("succeeded", None) == "return_existing"
    assert _payment_attempt_retry_action("pending", "https://checkout.example/pay") == "return_existing"
    assert _payment_attempt_retry_action("initiated", None) == "retry_checkout"
    assert _payment_attempt_retry_action("pending", None) == "retry_checkout"

    for terminal_status in ("failed", "cancelled", "refunded", "expired", "rejected"):
        assert _payment_attempt_retry_action(terminal_status, None) == "reject_terminal"
        assert _payment_attempt_retry_action(terminal_status, "https://checkout.example/pay") == "reject_terminal"


def test_payment_confirmation_only_accepts_open_attempt_states():
    from app.payments.router import _payment_state_can_be_confirmed

    assert _payment_state_can_be_confirmed("initiated") is True
    assert _payment_state_can_be_confirmed("pending") is True
    for terminal_status in ("succeeded", "failed", "cancelled", "refunded", "expired"):
        assert _payment_state_can_be_confirmed(terminal_status) is False


def test_terminal_payment_idempotency_retry_returns_conflict_without_provider_call():
    import asyncio
    from datetime import datetime, timedelta, timezone
    from uuid import UUID

    from fastapi import HTTPException, Response

    from app.payments.contracts import CheckoutSession
    from app.payments.router import PaymentCreateBody, create_payment_router

    booking_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    now = datetime.now(timezone.utc)

    class Result:
        def __init__(self, row):
            self.row = row

        def mappings(self):
            return self

        def first(self):
            return self.row

    class Principal:
        user_id = "passenger-test"

    class Provider:
        def __init__(self):
            self.calls = 0

        async def create_checkout(self, **kwargs):
            self.calls += 1
            return CheckoutSession("should-not-be-created", "https://invalid.example/checkout")

        async def verify_webhook(self, **kwargs):
            raise AssertionError("Webhook verification is not part of checkout retry")

        async def lookup_transaction(self, **kwargs):
            raise AssertionError("Transaction lookup is not part of checkout retry")

    class Session:
        def __init__(self, terminal_status):
            self.terminal_status = terminal_status
            self.rollbacks = 0
            self.commits = 0

        async def execute(self, statement, params=None):
            sql = str(statement)
            if "from public.bookings b" in sql:
                return Result({
                    "id": str(booking_id),
                    "passenger_user_id": "passenger-test",
                    "trip_id": "trip-test",
                    "booking_status": "pending",
                    "amount_minor": 25000,
                    "currency": "ETB",
                    "created_at": now,
                    "trip_status": "scheduled",
                    "departure_at": now + timedelta(hours=3),
                })
            if "from public.payments" in sql and "idempotency_key" in sql:
                return Result({
                    "id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
                    "booking_id": str(booking_id),
                    "provider": "testpay",
                    "status": self.terminal_status,
                    "amount_minor": 25000,
                    "currency": "ETB",
                    "provider_reference": "terminal-reference",
                    "checkout_url": None,
                    "expires_at": None,
                })
            raise AssertionError(f"Unexpected SQL in terminal retry test: {sql}")

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    for terminal_status in ("failed", "cancelled", "refunded"):
        provider = Provider()
        session = Session(terminal_status)
        router = create_payment_router(
            get_db_session=lambda: None,
            require_passenger=lambda: Principal(),
            user_id_getter=lambda principal: principal.user_id,
            providers=PaymentProviderRegistry(providers={"testpay": provider}),
        )
        endpoint = next(
            route.endpoint for route in router.routes
            if route.path == "/bookings/{booking_id}/payments"
        )

        try:
            asyncio.run(endpoint(
                booking_id,
                PaymentCreateBody(provider="testpay"),
                Response(),
                "retry-key-2026-001",
                Principal(),
                session,
            ))
        except HTTPException as exc:
            assert exc.status_code == 409
            assert exc.detail["code"] == "payment_attempt_terminal"
            assert exc.detail["payment_status"] == terminal_status
        else:
            raise AssertionError(f"Expected terminal conflict for {terminal_status}")

        assert provider.calls == 0
        assert session.rollbacks == 1
        assert session.commits == 0
