"""Extended tests for PaymentProviderRegistry with real provider entries.

The existing test_payment_validation.py only covers the empty-registry case.
These tests verify the populated registry: provider lookup, merchant account
resolution, case normalisation, and name enumeration.
"""
import pytest

from app.payments.registry import PaymentProviderRegistry


class _StubProvider:
    """Minimal provider stub – the registry only stores references."""


TELEBIRR = _StubProvider()
CHAPA = _StubProvider()


@pytest.fixture
def registry():
    return PaymentProviderRegistry(
        providers={"TeleBirr": TELEBIRR, "Chapa": CHAPA},
        expected_merchant_accounts={
            "TeleBirr": "  MERCHANT-001  ",
            "Chapa": "MERCHANT-002",
        },
    )


# --- provider lookup ---


def test_registered_provider_is_returned_by_exact_lowercase_name(registry):
    assert registry.get("telebirr") is TELEBIRR


def test_registered_provider_lookup_is_case_insensitive(registry):
    assert registry.get("TeleBirr") is TELEBIRR
    assert registry.get("TELEBIRR") is TELEBIRR


def test_unregistered_provider_name_returns_none(registry):
    assert registry.get("mpesa") is None


def test_all_registered_providers_are_accessible(registry):
    assert registry.get("chapa") is CHAPA
    assert registry.get("telebirr") is TELEBIRR


# --- merchant account resolution ---


def test_configured_merchant_account_is_returned_stripped(registry):
    assert registry.expected_merchant_account("telebirr") == "MERCHANT-001"


def test_merchant_account_lookup_is_case_insensitive(registry):
    assert registry.expected_merchant_account("CHAPA") == "MERCHANT-002"


def test_unconfigured_merchant_account_returns_none(registry):
    assert registry.expected_merchant_account("mpesa") is None


def test_blank_merchant_account_value_is_excluded():
    reg = PaymentProviderRegistry(
        providers={"somebank": _StubProvider()},
        expected_merchant_accounts={"somebank": "   "},
    )
    assert reg.expected_merchant_account("somebank") is None


def test_non_string_merchant_account_value_is_excluded():
    reg = PaymentProviderRegistry(
        providers={"somebank": _StubProvider()},
        expected_merchant_accounts={"somebank": None},  # type: ignore[arg-type]
    )
    assert reg.expected_merchant_account("somebank") is None


# --- name enumeration ---


def test_configured_names_returns_sorted_provider_names(registry):
    assert registry.configured_names() == ("chapa", "telebirr")


def test_configured_names_is_empty_for_empty_registry():
    assert PaymentProviderRegistry().configured_names() == ()


def test_configured_names_reflects_only_provider_keys_not_merchant_map():
    reg = PaymentProviderRegistry(
        providers={"alpha": _StubProvider()},
        expected_merchant_accounts={"alpha": "M-1", "orphan": "M-2"},
    )
    assert reg.configured_names() == ("alpha",)


# --- constructor normalisation ---


def test_provider_keys_are_lowercased_at_construction_time():
    reg = PaymentProviderRegistry(
        providers={"UPPERCASE_PROVIDER": _StubProvider()},
    )
    assert reg.get("uppercase_provider") is not None
    assert reg.get("UPPERCASE_PROVIDER") is not None
