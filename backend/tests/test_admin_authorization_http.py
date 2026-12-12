"""HTTP-level authorization tests for admin endpoints.

These tests exercise FastAPI's real dependency chain while replacing only the
authenticated principal and database session. They prove non-admin roles are
rejected before admin handlers can query the database.
"""
import httpx
import pytest
from fastapi import FastAPI

from app.api.v1.routes.admin import router as admin_router
from app.core.auth import require_current_user
from app.core.db import get_session


@pytest.mark.parametrize("role", ["passenger", "driver", "operator"])
@pytest.mark.parametrize("path", ["/admin/dashboard", "/admin/users"])
@pytest.mark.asyncio
async def test_non_admin_roles_cannot_access_admin_http_endpoints(role, path):
    app = FastAPI()
    app.include_router(admin_router, prefix="/admin")
    database_calls = []

    async def principal_override():
        return {
            "user_id": "11111111-1111-1111-1111-111111111111",
            "account_status": "active",
            "roles": [role],
        }

    async def session_override():
        database_calls.append("requested")
        return None

    app.dependency_overrides[require_current_user] = principal_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        response = await client.get(path)

    assert response.status_code == 403
    assert response.json()["detail"] == (
        "Your account does not have permission for this operation"
    )
    assert database_calls == []


@pytest.mark.asyncio
async def test_admin_role_passes_authorization_dependency_for_dashboard():
    app = FastAPI()
    app.include_router(admin_router, prefix="/admin")

    class MappingRows:
        def __init__(self, row=None, rows=None):
            self.row = row
            self.rows = rows or []

        def one(self):
            return self.row

        def all(self):
            return self.rows

    class Result:
        def __init__(self, row=None, rows=None):
            self.data = MappingRows(row=row, rows=rows)

        def mappings(self):
            return self.data

    class Session:
        def __init__(self):
            self.calls = 0

        async def execute(self, statement, params=None):
            self.calls += 1
            if self.calls == 1:
                return Result(row={
                    "total_users": 0,
                    "pending_users": 0,
                    "pending_operators": 0,
                    "pending_vehicles": 0,
                    "active_trips": 0,
                    "confirmed_bookings": 0,
                    "successful_payments": 0,
                    "accepted_scans": 0,
                })
            return Result(rows=[])

    session = Session()

    async def principal_override():
        return {
            "user_id": "22222222-2222-2222-2222-222222222222",
            "account_status": "active",
            "roles": ["admin"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = principal_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        response = await client.get("/admin/dashboard")

    assert response.status_code == 200
    assert response.json()["metrics"]["total_users"] == 0
    assert response.json()["pending_approvals"] == []
    assert session.calls == 2
