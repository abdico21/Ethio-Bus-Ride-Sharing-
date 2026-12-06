from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import admin


class FakeMappings:
    def __init__(self, row=None): self.row = row
    def one_or_none(self): return self.row


class FakeResult:
    def __init__(self, row=None): self.row = row
    def mappings(self): return FakeMappings(self.row)


class FakeSession:
    def __init__(self, row=None): self.row = row; self.calls = []
    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return FakeResult(self.row)
    async def commit(self): self.calls.append(("COMMIT", {}))


@pytest.mark.asyncio
async def test_admin_user_status_rejects_unknown_status_before_database_write():
    session = FakeSession()
    with pytest.raises(HTTPException) as error:
        await admin.change_user_status(UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"), admin.StatusChange(status="owner"),
            {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert error.value.status_code == 422
    assert session.calls == []


@pytest.mark.asyncio
async def test_admin_cannot_suspend_own_account():
    session = FakeSession()
    with pytest.raises(HTTPException) as error:
        await admin.change_user_status(UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"), admin.StatusChange(status="suspended"),
            {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert error.value.status_code == 400
    assert session.calls == []


@pytest.mark.asyncio
async def test_vehicle_status_change_is_audited_and_committed():
    session = FakeSession({"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "plate_number": "AA-12345", "status": "verified"})
    result = await admin.change_vehicle_status(UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"), admin.StatusChange(status="verified", reason="Documents checked"),
        {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert result["status"] == "verified"
    assert len(session.calls) == 3
    assert "audit_logs" in session.calls[1][0]
    assert session.calls[2][0] == "COMMIT"

class FakeAllMappings:
    def all(self): return []

class FakeListResult:
    def mappings(self): return FakeAllMappings()

class FakeListSession:
    def __init__(self): self.calls = []
    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return FakeListResult()

@pytest.mark.asyncio
@pytest.mark.parametrize("endpoint,expected_table", [
    (admin.list_operators, "public.operators"),
    (admin.list_vehicles, "public.vehicles"),
    (admin.list_trips, "public.bus_trips"),
    (admin.list_routes, "public.routes"),
])
async def test_admin_resource_lists_are_bounded_and_query_expected_tables(endpoint, expected_table):
    session = FakeListSession()
    result = await endpoint(limit=50, admin={"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session=session)
    assert result["items"] == []
    assert result["limit"] == 50
    assert expected_table in session.calls[0][0]

@pytest.mark.asyncio
async def test_route_activation_is_audited_and_committed():
    session = FakeSession({"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "active": False})
    result = await admin.set_route_active(UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"), False,
        {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert result["active"] is False
    assert "audit_logs" in session.calls[1][0]
    assert session.calls[2][0] == "COMMIT"
