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
    def scalar_one(self):
        if isinstance(self.row, dict): return next(iter(self.row.values()))
        return self.row


class FakeSession:
    def __init__(self, row=None): self.row = row; self.calls = []
    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return FakeResult(self.row)
    async def commit(self): self.calls.append(("COMMIT", {}))
    async def rollback(self): self.calls.append(("ROLLBACK", {}))


class SequencedFakeSession(FakeSession):
    def __init__(self, rows):
        super().__init__()
        self.rows = list(rows)

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        row = self.rows.pop(0) if self.rows else None
        return FakeResult(row)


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
async def test_operator_cannot_be_suspended_while_active_trips_exist():
    session = SequencedFakeSession([
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "display_name": "Operator", "status": "active"},
        1,
    ])
    with pytest.raises(HTTPException) as error:
        await admin.change_operator_status(
            UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            admin.StatusChange(status="suspended", reason="Compliance review"),
            {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session,
        )
    assert error.value.status_code == 409
    assert "join public.vehicles" in session.calls[1][0]
    assert "scheduled" in session.calls[1][0] and "boarding" in session.calls[1][0] and "in_progress" in session.calls[1][0]
    assert session.calls[-1][0] == "ROLLBACK"
    assert not any("update public.operators" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_operator_can_be_suspended_after_active_trips_are_cleared():
    session = SequencedFakeSession([
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "display_name": "Operator", "status": "active"},
        0,
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "display_name": "Operator", "status": "suspended"},
        None,
    ])
    result = await admin.change_operator_status(
        UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        admin.StatusChange(status="suspended", reason="Compliance review"),
        {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session,
    )
    assert result["status"] == "suspended"
    assert "for update" in session.calls[0][0].lower()
    assert "update public.operators" in session.calls[2][0]
    assert "audit_logs" in session.calls[3][0]
    assert session.calls[4][0] == "COMMIT"


@pytest.mark.asyncio
async def test_vehicle_status_change_is_audited_and_committed():
    session = SequencedFakeSession([
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "plate_number": "AA-12345", "status": "pending"},
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "plate_number": "AA-12345", "status": "verified"},
    ])
    result = await admin.change_vehicle_status(UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"), admin.StatusChange(status="verified", reason="Documents checked"),
        {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert result["status"] == "verified"
    assert len(session.calls) == 4
    assert "update public.vehicles" in session.calls[1][0]
    assert "audit_logs" in session.calls[2][0]
    assert session.calls[3][0] == "COMMIT"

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
    session = SequencedFakeSession([
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "active": False},
        {"id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa", "active": True},
    ])
    result = await admin.set_route_active(UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"), True,
        {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"}, session)
    assert result["active"] is True
    assert "update public.routes" in session.calls[1][0]
    assert "audit_logs" in session.calls[2][0]
    assert session.calls[3][0] == "COMMIT"


@pytest.mark.asyncio
async def test_trip_create_rejects_naive_departure_time_before_database_write():
    session = FakeSession()
    payload = admin.TripCreate(
        route_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        vehicle_id=UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        driver_user_id=UUID("cccccccc-cccc-cccc-cccc-cccccccccccc"),
        departure_at=__import__("datetime").datetime(2027, 1, 1, 10, 0),
        fare_minor=10000,
        seat_codes=["1"],
    )
    with pytest.raises(HTTPException) as error:
        await admin.create_trip(payload, {"user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd"}, session)
    assert error.value.status_code == 422
    assert session.calls == []


@pytest.mark.asyncio
async def test_trip_create_rejects_duplicate_seat_codes():
    from datetime import datetime, timezone
    session = FakeSession()
    payload = admin.TripCreate(
        route_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        vehicle_id=UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        driver_user_id=UUID("cccccccc-cccc-cccc-cccc-cccccccccccc"),
        departure_at=datetime(2027, 1, 1, 10, 0, tzinfo=timezone.utc),
        fare_minor=10000,
        seat_codes=["A1", " A1 "],
    )
    with pytest.raises(HTTPException) as error:
        await admin.create_trip(payload, {"user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd"}, session)
    assert error.value.status_code == 422
    assert session.calls == []


@pytest.mark.asyncio
async def test_trip_create_requires_eligible_route_vehicle_and_driver():
    from datetime import datetime, timezone
    session = FakeSession()
    payload = admin.TripCreate(
        route_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        vehicle_id=UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        driver_user_id=UUID("cccccccc-cccc-cccc-cccc-cccccccccccc"),
        departure_at=datetime(2027, 1, 1, 10, 0, tzinfo=timezone.utc),
        fare_minor=10000,
        seat_codes=["A1"],
    )
    with pytest.raises(HTTPException) as error:
        await admin.create_trip(payload, {"user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd"}, session)
    assert error.value.status_code == 422
    assert len(session.calls) == 1
    assert "v.status = 'verified'" in session.calls[0][0]
    assert "op.status = 'active'" in session.calls[0][0]
    assert "join public.operators op on op.id = v.operator_id" in session.calls[0][0]
    assert "for update of op, v, d, r" in session.calls[0][0].lower()
    assert "ur.role = 'driver'" in session.calls[0][0]

@pytest.mark.asyncio
async def test_payment_reconciliation_queue_is_bounded_and_excludes_raw_webhook_payload():
    session = FakeListSession()
    result = await admin.list_payment_reconciliation(
        limit=75,
        admin={"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"},
        session=session,
    )
    assert result == {"items": [], "limit": 75}
    sql = session.calls[0][0]
    assert "public.payment_webhook_events" in sql
    assert "payment_succeeded_booking_not_confirmed" in sql
    assert "late_success_refund_review_required" in sql
    assert "payload_sha256" not in sql
    assert "payload" not in sql.lower()
    assert session.calls[0][1] == {"limit": 75}
