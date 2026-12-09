from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import admin


class Result:
    def __init__(self, row=None, scalar=None):
        self.row = row
        self.scalar = scalar

    def mappings(self):
        return self

    def one_or_none(self):
        return self.row

    def scalar_one(self):
        return self.scalar


class FleetSession:
    def __init__(self, resource, active_trip_count=0):
        self.resource = resource
        self.active_trip_count = active_trip_count
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        sql = str(statement).lower()
        self.calls.append((sql, params))
        if "from public.vehicles where id" in sql:
            return Result({"id": params["id"], "plate_number": "ET-12345", "status": "verified"})
        if "from public.routes where id" in sql:
            return Result({"id": params["id"], "active": True})
        if "select count(*)::int" in sql and "from public.bus_trips" in sql:
            return Result(scalar=self.active_trip_count)
        if "update public.vehicles" in sql:
            return Result({"id": params["id"], "plate_number": "ET-12345", "status": params["status"]})
        if "update public.routes" in sql:
            return Result({"id": params["id"], "active": params["active"]})
        if "insert into public.audit_logs" in sql:
            return Result()
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_vehicle_cannot_be_deactivated_while_assigned_to_active_trip():
    vehicle_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = FleetSession("vehicle", active_trip_count=1)

    with pytest.raises(HTTPException) as error:
        await admin.change_vehicle_status(
            vehicle_id,
            admin.StatusChange(status="inactive", reason="Maintenance"),
            {"user_id": "admin-test"},
            session,
        )

    assert error.value.status_code == 409
    assert not any("update public.vehicles" in sql for sql, _ in session.calls)
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_route_cannot_be_deactivated_while_active_trip_exists():
    route_id = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
    session = FleetSession("route", active_trip_count=1)

    with pytest.raises(HTTPException) as error:
        await admin.set_route_active(
            route_id,
            False,
            {"user_id": "admin-test"},
            session,
        )

    assert error.value.status_code == 409
    assert not any("update public.routes" in sql for sql, _ in session.calls)
    assert session.rollbacks == 1
    assert session.commits == 0
