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


class TripStatusSession:
    def __init__(self, status="scheduled", active_count=0):
        self.status = status
        self.active_count = active_count
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        sql = str(statement).lower()
        self.calls.append((sql, params))
        if "select status::text as status" in sql:
            return Result({"status": self.status})
        if "select count(*)::int as active_count" in sql:
            return Result(scalar=self.active_count)
        if "update public.bus_trips" in sql:
            self.status = params["status"]
            return Result({"id": params["id"], "status": self.status})
        if "insert into public.audit_logs" in sql:
            return Result()
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_trip_cancellation_is_blocked_when_active_bookings_exist():
    trip_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = TripStatusSession(status="scheduled", active_count=2)

    with pytest.raises(HTTPException) as error:
        await admin.change_trip_status(
            trip_id,
            admin.StatusChange(status="cancelled", reason="Road closure"),
            {"user_id": "admin-test"},
            session,
        )

    assert error.value.status_code == 409
    assert not any("update public.bus_trips" in sql for sql, _ in session.calls)
    count_query = next(sql for sql, _ in session.calls if "select count(*)::int as active_count" in sql)
    assert "p.status = 'succeeded'" in count_query
    assert "p.expires_at" in count_query
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_trip_cancellation_succeeds_when_no_active_bookings_exist():
    trip_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = TripStatusSession(status="scheduled", active_count=0)

    result = await admin.change_trip_status(
        trip_id,
        admin.StatusChange(status="cancelled", reason="Road closure"),
        {"user_id": "admin-test"},
        session,
    )

    assert result["status"] == "cancelled"
    assert any("for update" in sql for sql, _ in session.calls)
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_completed_trip_cannot_be_reopened():
    trip_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = TripStatusSession(status="completed", active_count=0)

    with pytest.raises(HTTPException) as error:
        await admin.change_trip_status(
            trip_id,
            admin.StatusChange(status="scheduled"),
            {"user_id": "admin-test"},
            session,
        )

    assert error.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_trip_status_cannot_move_backwards():
    trip_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = TripStatusSession(status="in_progress", active_count=0)

    with pytest.raises(HTTPException) as error:
        await admin.change_trip_status(
            trip_id,
            admin.StatusChange(status="scheduled"),
            {"user_id": "admin-test"},
            session,
        )

    assert error.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0
