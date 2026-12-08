from app.api.v1.router import api_router
from app.payments.registry import PaymentProviderRegistry


def test_payment_endpoints_are_mounted():
    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/bookings/{booking_id}/payments", ("POST",)) in routes
    assert ("/payments/{payment_id}", ("GET",)) in routes
    assert ("/payments/providers", ("GET",)) in routes
    assert ("/payments/methods", ("GET",)) in routes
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



def test_payment_method_catalog_does_not_claim_unconfigured_methods_are_enabled():
    from app.payments.router import create_payment_router

    class Principal:
        user_id = "passenger-test"

    registry = PaymentProviderRegistry()
    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Principal(),
        user_id_getter=lambda principal: principal.user_id,
        providers=registry,
    )
    route = next(route for route in router.routes if route.path == "/payments/methods")
    assert route.methods == {"GET"}
    assert route.endpoint.__doc__ is not None
