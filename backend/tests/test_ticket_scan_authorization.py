from datetime import datetime, timezone
from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import tickets
from app.tickets.service import build_signed_qr_payload


SECRET = "qr-scan-test-secret-with-at-least-32-bytes"


class FakeMappings:
    def __init__(self, row=None):
        self.row = row

    def first(self):
        return self.row


class FakeResult:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return FakeMappings(self.row)

    def first(self):
        return self.row


class FakeSession:
    def __init__(self, results=None):
        self.results = list(results or [])
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return self.results.pop(0) if self.results else FakeResult()

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


def make_qr():
    return build_signed_qr_payload(
        booking_id="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        public_ticket_code="ETHIO-TEST-001",
        issued_at=datetime(2026, 12, 9, tzinfo=timezone.utc),
        secret=SECRET,
    )


def ticket_row(qr_payload):
    return {
        "ticket_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        "public_ticket_code": "ETHIO-TEST-001",
        "qr_payload": qr_payload,
        "revoked_at": None,
        "booking_status": "confirmed",
        "vehicle_status": "verified",
        "trip_id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
        "trip_status": "boarding",
        "driver_user_id": "driver-1",
        "operator_id": "operator-org-1",
        "operator_owner_user_id": "operator-1",
    }


@pytest.mark.asyncio
async def test_driver_not_assigned_to_trip_cannot_scan(monkeypatch):
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", SECRET)
    qr = make_qr()
    session = FakeSession([FakeResult(ticket_row(qr))])

    with pytest.raises(HTTPException) as error:
        await tickets.scan_ticket(
            tickets.TicketScanRequest(qr_payload=qr),
            {"user_id": "other-driver", "roles": ["driver"]},
            session,
        )

    assert error.value.status_code == 403
    assert session.rollbacks == 1
    assert session.commits == 0
    assert len(session.calls) == 1


@pytest.mark.asyncio
async def test_operator_must_own_trip_fleet_before_scanning(monkeypatch):
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", SECRET)
    qr = make_qr()
    session = FakeSession([FakeResult(ticket_row(qr))])

    with pytest.raises(HTTPException) as error:
        await tickets.scan_ticket(
            tickets.TicketScanRequest(qr_payload=qr),
            {"user_id": "different-operator", "roles": ["operator"]},
            session,
        )

    assert error.value.status_code == 403
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_operator_ownership_is_rechecked_under_row_lock_before_scan(monkeypatch):
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", SECRET)
    qr = make_qr()
    session = FakeSession([
        FakeResult(ticket_row(qr)),
        FakeResult(row=None),
    ])

    with pytest.raises(HTTPException) as error:
        await tickets.scan_ticket(
            tickets.TicketScanRequest(qr_payload=qr),
            {"user_id": "operator-1", "roles": ["operator"]},
            session,
        )

    assert error.value.status_code == 403
    assert "from public.operators" in session.calls[1][0].lower()
    assert "owner_user_id = :user_id" in session.calls[1][0].lower()
    assert session.calls[1][1] == {
        "operator_id": "operator-org-1",
        "user_id": "operator-1",
    }
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_second_scan_is_recorded_as_duplicate(monkeypatch):
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", SECRET)
    qr = make_qr()
    session = FakeSession([
        FakeResult(ticket_row(qr)),
        FakeResult(row=("previous-accepted-scan",)),
    ])

    result = await tickets.scan_ticket(
        tickets.TicketScanRequest(qr_payload=qr, device_id="gate-device-1"),
        {"user_id": "driver-1", "roles": ["driver"]},
        session,
    )

    assert result == {
        "result": "duplicate",
        "reason": "ticket_already_used",
        "ticket_code": "ETHIO-TEST-001",
    }
    assert "result = 'accepted'" in session.calls[1][0]
    assert "duplicate" in session.calls[2][0]
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_first_valid_scan_records_one_acceptance_and_audit(monkeypatch):
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", SECRET)
    qr = make_qr()
    session = FakeSession([
        FakeResult(ticket_row(qr)),
        FakeResult(row=None),
    ])

    result = await tickets.scan_ticket(
        tickets.TicketScanRequest(qr_payload=qr, device_id="gate-device-2"),
        {"user_id": "driver-1", "roles": ["driver"]},
        session,
    )

    assert result["result"] == "accepted"
    assert result["ticket_code"] == "ETHIO-TEST-001"
    scan_sql, scan_params = session.calls[2]
    assert "insert into public.ticket_scans" in scan_sql
    assert "values (:ticket_id, :scanned_by, 'accepted', :device_id)" in scan_sql
    assert scan_params == {
        "ticket_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "scanned_by": "driver-1",
        "device_id": "gate-device-2",
    }
    assert "ticket.boarding.accepted" in session.calls[3][0]
    assert session.commits == 1
    assert session.rollbacks == 0



class ListMappings:
    def __init__(self, rows):
        self.rows = rows

    def all(self):
        return self.rows

    def first(self):
        return self.rows[0] if self.rows else None


class PassengerTicketReadSession:
    def __init__(self, rows):
        self.rows = rows
        self.calls = []

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        # The endpoint first checks for paid bookings missing tickets, then
        # reads the passenger's issued tickets. This fixture has no missing
        # tickets, so return an empty first result and the fixture rows second.
        rows = [] if len(self.calls) == 1 else self.rows
        return type("Result", (), {"mappings": lambda _self: ListMappings(rows)})()

    async def commit(self):
        return None

    async def rollback(self):
        return None


@pytest.mark.asyncio
async def test_passenger_ticket_list_is_scoped_to_authenticated_owner():
    session = PassengerTicketReadSession([{
        "id": "ticket-1",
        "booking_id": "booking-1",
        "public_ticket_code": "ETHIO-TEST-001",
    }])

    result = await tickets.list_my_tickets(
        user={"user_id": "passenger-1", "roles": ["passenger"]},
        session=session,
    )

    sql, params = session.calls[0]
    assert "b.passenger_user_id = :user_id" in sql
    assert params == {"user_id": "passenger-1"}
    assert result["items"][0]["id"] == "ticket-1"


@pytest.mark.asyncio
async def test_passenger_ticket_detail_is_scoped_to_authenticated_owner():
    session = PassengerTicketReadSession([])
    ticket_id = UUID("dddddddd-dddd-dddd-dddd-dddddddddddd")

    with pytest.raises(HTTPException) as error:
        await tickets.get_my_ticket(
            ticket_id,
            user={"user_id": "passenger-2", "roles": ["passenger"]},
            session=session,
        )

    sql, params = session.calls[0]
    assert "b.passenger_user_id = :user_id" in sql
    assert params == {
        "ticket_id": str(ticket_id),
        "user_id": "passenger-2",
    }
    assert error.value.status_code == 404
