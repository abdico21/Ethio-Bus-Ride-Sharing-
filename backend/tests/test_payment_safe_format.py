"""Tests for the _safe_payment helper in app/payments/router.py.

This private helper serialises a payment mapping into a consistent API dict.
It is not tested anywhere else in the suite.
"""
from datetime import datetime, timezone

import pytest

from app.payments.router import _safe_payment


def _payment(**overrides):
    base = {
        "id": "pay-001",
        "booking_id": "book-001",
        "provider": "telebirr",
        "status": "pending",
        "amount_minor": 25000,
        "currency": "ETB",
        "provider_reference": "REF-001",
        "checkout_url": "https://pay.example.com/checkout/001",
        "expires_at": None,
        "created_at": None,
        "updated_at": None,
    }
    base.update(overrides)
    return base


def test_safe_payment_includes_all_required_fields():
    result = _safe_payment(_payment())
    assert "id" in result
    assert "booking_id" in result
    assert "provider" in result
    assert "status" in result
    assert "amount_minor" in result
    assert "currency" in result
    assert "provider_reference" in result
    assert "expires_at" in result
    assert "created_at" in result
    assert "updated_at" in result


def test_safe_payment_includes_checkout_url_by_default():
    result = _safe_payment(_payment())
    assert "checkout_url" in result
    assert result["checkout_url"] == "https://pay.example.com/checkout/001"


def test_safe_payment_excludes_checkout_url_when_flag_is_false():
    result = _safe_payment(_payment(), include_checkout=False)
    assert "checkout_url" not in result


def test_safe_payment_serialises_expires_at_as_iso_string():
    dt = datetime(2027, 1, 15, 12, 0, 0, tzinfo=timezone.utc)
    result = _safe_payment(_payment(expires_at=dt))
    assert result["expires_at"] == dt.isoformat()


def test_safe_payment_serialises_created_at_as_iso_string():
    dt = datetime(2026, 12, 12, 8, 30, 0, tzinfo=timezone.utc)
    result = _safe_payment(_payment(created_at=dt))
    assert result["created_at"] == dt.isoformat()


def test_safe_payment_serialises_updated_at_as_iso_string():
    dt = datetime(2026, 12, 12, 9, 0, 0, tzinfo=timezone.utc)
    result = _safe_payment(_payment(updated_at=dt))
    assert result["updated_at"] == dt.isoformat()


def test_safe_payment_converts_amount_minor_to_int():
    result = _safe_payment(_payment(amount_minor="25000"))
    assert result["amount_minor"] == 25000
    assert isinstance(result["amount_minor"], int)


def test_safe_payment_none_datetimes_are_serialised_as_none():
    result = _safe_payment(_payment(expires_at=None, created_at=None, updated_at=None))
    assert result["expires_at"] is None
    assert result["created_at"] is None
    assert result["updated_at"] is None


def test_safe_payment_preserves_provider_reference():
    result = _safe_payment(_payment(provider_reference="TXN-20261212-001"))
    assert result["provider_reference"] == "TXN-20261212-001"
