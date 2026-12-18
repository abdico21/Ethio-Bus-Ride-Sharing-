"""Regression tests for unverified phone/password account identifiers."""
import pytest
from pydantic import ValidationError

from app.api.v1.routes.phone_auth import PhoneCredentials, PhoneSignup, _auth_email


def test_internal_email_alias_is_deterministic_and_does_not_expose_phone():
    phone = "+251912345678"
    alias = _auth_email(phone)
    assert alias == _auth_email(phone)
    assert phone not in alias
    assert alias.endswith("@auth.ethiobus.invalid")


def test_distinct_phone_numbers_have_distinct_internal_aliases():
    assert _auth_email("+251912345678") != _auth_email("+251911111111")


def test_phone_credentials_require_e164_and_minimum_password_length():
    assert PhoneCredentials(phone="+251912345678", password="password123")
    with pytest.raises(ValidationError):
        PhoneCredentials(phone="0912345678", password="password123")
    with pytest.raises(ValidationError):
        PhoneCredentials(phone="+251912345678", password="short")


def test_phone_signup_accepts_optional_display_name():
    signup = PhoneSignup(phone="+251912345678", password="password123", full_name="Test Passenger")
    assert signup.full_name == "Test Passenger"
