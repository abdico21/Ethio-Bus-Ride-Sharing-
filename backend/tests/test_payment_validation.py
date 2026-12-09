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


@pytest.mark.parametrize(
    ("booking_status", "age_seconds", "payment_expired", "expected"),
    [
        ("pending", 120, False, False),
        ("pending", 601, False, True),
        ("pending", 120, True, True),
        ("cancelled", 120, False, True),
        (None, 120, False, True),
        ("pending", None, False, True),
    ],
)
def test_late_or_expired_payment_success_requires_reconciliation(
    booking_status, age_seconds, payment_expired, expected
):
    from datetime import datetime, timedelta, timezone

    from app.payments.router import _payment_success_requires_reconciliation

    now = datetime.now(timezone.utc)
    created_at = now - timedelta(seconds=age_seconds) if age_seconds is not None else None
    expires_at = now - timedelta(seconds=1) if payment_expired else now + timedelta(minutes=5)

    assert _payment_success_requires_reconciliation(
        booking_status=booking_status,
        booking_created_at=created_at,
        payment_expires_at=expires_at,
        now=now,
    ) is expected


@pytest.mark.parametrize("payment_status", ["initiated", "pending"])
def test_open_payment_states_can_be_confirmed(payment_status):
    from app.payments.router import _payment_state_can_be_confirmed

    assert _payment_state_can_be_confirmed(payment_status) is True


@pytest.mark.parametrize(
    "payment_status",
    ["succeeded", "failed", "cancelled", "refunded", "expired", "unknown"],
)
def test_terminal_or_unknown_payment_states_cannot_be_confirmed(payment_status):
    from app.payments.router import _payment_state_can_be_confirmed

    assert _payment_state_can_be_confirmed(payment_status) is False


@pytest.mark.parametrize(
    ("booking_status", "expected"),
    [
        ("confirmed", None),
        ("cancelled", "payment_succeeded_booking_not_confirmed"),
        ("pending", "payment_succeeded_booking_not_confirmed"),
        (None, "payment_succeeded_booking_not_confirmed"),
    ],
)
def test_succeeded_payment_without_confirmed_booking_is_flagged_for_reconciliation(
    booking_status, expected
):
    from app.payments.router import _successful_payment_reconciliation_code

    assert _successful_payment_reconciliation_code(booking_status) == expected
