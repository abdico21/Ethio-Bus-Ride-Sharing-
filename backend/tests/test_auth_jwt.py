"""JWT verification regressions for Supabase access-token authentication."""
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi import HTTPException
from fastapi.security import HTTPAuthorizationCredentials

from app.core import auth


ISSUER = "https://example.supabase.co/auth/v1"
AUDIENCE = "authenticated"


@pytest.fixture
def signing_keys(monkeypatch):
    private_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    public_key = private_key.public_key()
    monkeypatch.setattr(auth.settings, "supabase_issuer", ISSUER)
    monkeypatch.setattr(auth.settings, "supabase_jwks_url", ISSUER + "/.well-known/jwks.json")
    monkeypatch.setattr(auth.settings, "supabase_audience", AUDIENCE)
    monkeypatch.setattr(
        auth,
        "get_jwks_client",
        lambda: SimpleNamespace(
            get_signing_key_from_jwt=lambda token: SimpleNamespace(key=public_key)
        ),
    )
    return private_key


def make_token(private_key, **overrides):
    now = datetime.now(timezone.utc)
    claims = {
        "sub": "11111111-1111-4111-8111-111111111111",
        "aud": AUDIENCE,
        "iss": ISSUER,
        "iat": now,
        "exp": now + timedelta(minutes=5),
    }
    claims.update(overrides)
    return jwt.encode(claims, private_key, algorithm="RS256")


def credentials(token):
    return HTTPAuthorizationCredentials(scheme="Bearer", credentials=token)


def test_supabase_jwt_accepts_valid_signature_issuer_audience_and_expiry(signing_keys):
    token = make_token(signing_keys)

    claims = auth.require_user(credentials(token))

    assert claims["sub"] == "11111111-1111-4111-8111-111111111111"
    assert claims["aud"] == AUDIENCE
    assert claims["iss"] == ISSUER


@pytest.mark.parametrize(
    "overrides",
    [
        {"iss": "https://wrong.example/auth/v1"},
        {"aud": "anonymous"},
        {"exp": datetime.now(timezone.utc) - timedelta(minutes=1)},
        {"sub": ""},
    ],
)
def test_supabase_jwt_rejects_invalid_required_claims(signing_keys, overrides):
    token = make_token(signing_keys, **overrides)

    with pytest.raises(HTTPException) as error:
        auth.require_user(credentials(token))

    assert error.value.status_code == 401
    assert error.value.headers["WWW-Authenticate"] == "Bearer"


def test_supabase_jwt_rejects_signature_from_untrusted_key(signing_keys):
    untrusted_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    token = make_token(untrusted_key)

    with pytest.raises(HTTPException) as error:
        auth.require_user(credentials(token))

    assert error.value.status_code == 401
