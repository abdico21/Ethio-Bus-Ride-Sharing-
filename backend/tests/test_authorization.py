import httpx
import pytest
from fastapi import Depends, FastAPI, HTTPException

from app.core.auth import (
    load_user_context,
    require_accessible_user,
    require_active_user,
    require_current_user,
    require_roles,
)


class FakeMappings:
    def __init__(self, rows):
        self.rows = rows

    def one(self):
        return self.rows[0]

    def one_or_none(self):
        return self.rows[0] if self.rows else None

    def all(self):
        return self.rows


class FakeResult:
    def __init__(self, rows):
        self._rows = rows

    def mappings(self):
        return FakeMappings(self._rows)


class FakeSession:
    def __init__(self, profile, roles):
        self.profile = profile
        self.roles = roles
        self.calls = 0

    async def execute(self, statement, params):
        self.calls += 1
        sql = str(statement)
        if "current_database()" in sql:
            return FakeResult([{
                "database_name": "test_db",
                "schema_name": "public",
                "database_user": "test_user",
                "profiles_relation": "profiles",
                "user_roles_relation": "user_roles",
            }])
        assert params["user_id"] == "user-123"
        return FakeResult([self.profile] if "from public.profiles" in sql else self.roles)


@pytest.mark.asyncio
async def test_load_user_context_uses_database_roles_and_status():
    session = FakeSession(
        {
            "id": "user-123",
            "full_name": "Test Passenger",
            "phone_e164": None,
            "preferred_language": "en",
            "status": "active",
        },
        [{"role": "passenger"}],
    )
    result = await load_user_context(session, "user-123")
    assert result["roles"] == ["passenger"]
    assert result["account_status"] == "active"
    assert session.calls == 3


@pytest.mark.asyncio
async def test_pending_account_is_blocked():
    with pytest.raises(HTTPException) as error:
        await require_active_user(
            {
                "user_id": "user-123",
                "account_status": "pending",
                "roles": ["passenger"],
            }
        )
    assert error.value.status_code == 403


@pytest.mark.asyncio
async def test_role_dependency_blocks_wrong_role():
    dependency = require_roles("admin")
    with pytest.raises(HTTPException) as error:
        await dependency(
            {
                "user_id": "user-123",
                "account_status": "active",
                "roles": ["passenger"],
            }
        )
    assert error.value.status_code == 403


@pytest.mark.asyncio
async def test_role_dependency_allows_matching_role():
    dependency = require_roles("driver", "operator")
    result = await dependency(
        {
            "user_id": "user-123",
            "account_status": "active",
            "roles": ["driver"],
        }
    )
    assert result["roles"] == ["driver"]


@pytest.mark.asyncio
async def test_pending_account_can_browse_transport_data():
    result = await require_accessible_user(
        {"user_id": "user-123", "account_status": "pending", "roles": ["passenger"]}
    )
    assert result["account_status"] == "pending"


@pytest.mark.asyncio
async def test_suspended_account_cannot_browse_transport_data():
    with pytest.raises(HTTPException) as error:
        await require_accessible_user(
            {"user_id": "user-123", "account_status": "suspended", "roles": ["passenger"]}
        )
    assert error.value.status_code == 403


def test_jwks_connection_failure_returns_service_unavailable(monkeypatch):
    from fastapi.security import HTTPAuthorizationCredentials
    from jwt.exceptions import PyJWKClientConnectionError

    from app.core import auth

    class UnavailableJwksClient:
        def get_signing_key_from_jwt(self, token):
            raise PyJWKClientConnectionError("JWKS endpoint unavailable")

    monkeypatch.setattr(auth.settings, "supabase_issuer", "https://project.example/auth/v1")
    monkeypatch.setattr(auth.settings, "supabase_jwks_url", "https://project.example/auth/v1/.well-known/jwks.json")
    monkeypatch.setattr(auth, "get_jwks_client", lambda: UnavailableJwksClient())

    credentials = HTTPAuthorizationCredentials(scheme="Bearer", credentials="test-token")
    with pytest.raises(HTTPException) as error:
        auth.require_user(credentials)

    assert error.value.status_code == 503
    assert error.value.detail == "Authentication service is temporarily unavailable"


@pytest.mark.parametrize(
    ("actual_roles", "required_role"),
    [
        (["passenger"], "driver"),
        (["passenger"], "operator"),
        (["passenger"], "admin"),
        (["driver"], "passenger"),
        (["driver"], "operator"),
        (["driver"], "admin"),
        (["operator"], "passenger"),
        (["operator"], "driver"),
        (["operator"], "admin"),
        (["admin"], "passenger"),
        (["admin"], "driver"),
        (["admin"], "operator"),
    ],
)
@pytest.mark.asyncio
async def test_role_matrix_rejects_every_cross_role_access(actual_roles, required_role):
    dependency = require_roles(required_role)
    with pytest.raises(HTTPException) as error:
        await dependency(
            {
                "user_id": "matrix-user",
                "account_status": "active",
                "roles": actual_roles,
            }
        )
    assert error.value.status_code == 403


@pytest.mark.parametrize("account_status", ["pending", "suspended", "rejected"])
@pytest.mark.asyncio
async def test_non_active_accounts_cannot_use_role_protected_endpoints(account_status):
    with pytest.raises(HTTPException) as error:
        await require_active_user(
            {
                "user_id": "inactive-user",
                "account_status": account_status,
                "roles": ["passenger", "driver", "operator", "admin"],
            }
        )
    assert error.value.status_code == 403


@pytest.mark.parametrize("account_status", ["pending", "active", "suspended", "rejected"])
@pytest.mark.parametrize("actual_roles", [["passenger"], ["driver"], ["operator"], ["admin"]])
@pytest.mark.parametrize("required_role", ["passenger", "driver", "operator", "admin"])
@pytest.mark.asyncio
async def test_role_protection_through_fastapi_dependency_resolution(
    account_status, actual_roles, required_role
):
    app = FastAPI()

    @app.get("/protected")
    async def protected(user: dict = Depends(require_roles(required_role))):
        return {"user_id": user["user_id"]}

    async def current_user_override():
        return {
            "user_id": "integration-user",
            "account_status": account_status,
            "roles": actual_roles,
        }

    app.dependency_overrides[require_current_user] = current_user_override
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.get("/protected")

    should_allow = account_status == "active" and required_role in actual_roles
    assert response.status_code == (200 if should_allow else 403)


@pytest.mark.parametrize("account_status", ["pending", "active", "suspended", "rejected"])
@pytest.mark.asyncio
async def test_transport_browsing_account_policy_through_fastapi(account_status):
    app = FastAPI()

    @app.get("/transport")
    async def transport_endpoint(user: dict = Depends(require_accessible_user)):
        return {"user_id": user["user_id"], "account_status": user["account_status"]}

    async def current_user_override():
        return {
            "user_id": "transport-user",
            "account_status": account_status,
            "roles": ["passenger"],
        }

    app.dependency_overrides[require_current_user] = current_user_override
    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.get("/transport")

    expected_status = 403 if account_status in {"suspended", "rejected"} else 200
    assert response.status_code == expected_status
    if expected_status == 200:
        assert response.json()["account_status"] == account_status
