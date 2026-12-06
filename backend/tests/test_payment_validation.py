import pytest

from app.payments.registry import PaymentProviderRegistry
from app.payments.validation import validate_idempotency_key, validate_provider_code


def test_valid_idempotency_key_is_preserved():
    assert validate_idempotency_key("booking:retry-0001") == "booking:retry-0001"


@pytest.mark.parametrize("value", ["", "short", "x" * 129, "has spaces 123", "bad/format-123"])
def test_invalid_idempotency_key_is_rejected(value):
    with pytest.raises(ValueError):
        validate_idempotency_key(value)


def test_provider_code_is_normalized():
    assert validate_provider_code(" TeleBirr ") == "telebirr"


def test_invalid_provider_code_is_rejected():
    with pytest.raises(ValueError):
        validate_provider_code("https://attacker.example")


def test_registry_has_no_implicit_or_mock_provider():
    registry = PaymentProviderRegistry()
    assert registry.get("telebirr") is None
    assert registry.configured_names() == ()
