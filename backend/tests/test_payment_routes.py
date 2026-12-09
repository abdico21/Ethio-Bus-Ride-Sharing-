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
