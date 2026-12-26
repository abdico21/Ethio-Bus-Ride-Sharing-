import json
from datetime import datetime, timezone

import pytest

from app.tickets.service import build_signed_qr_payload, verify_signed_qr_payload


SECRET = "local-test-secret-that-is-at-least-32-bytes-long"


def test_signed_ticket_qr_payload_verifies():
    payload = build_signed_qr_payload(
        booking_id="booking-123",
        public_ticket_code="ticket-code-456",
        issued_at=datetime(2026, 12, 4, tzinfo=timezone.utc),
        secret=SECRET,
    )
    assert verify_signed_qr_payload(payload, SECRET)


def test_signed_ticket_qr_payload_rejects_tampering():
    payload = build_signed_qr_payload(
        booking_id="booking-123",
        public_ticket_code="ticket-code-456",
        issued_at=datetime(2026, 12, 4, tzinfo=timezone.utc),
        secret=SECRET,
    )
    envelope = json.loads(payload)
    envelope["claims"]["booking_id"] = "another-booking"
    assert not verify_signed_qr_payload(json.dumps(envelope), SECRET)


def test_ticket_signing_requires_strong_secret():
    with pytest.raises(ValueError):
        build_signed_qr_payload(
            booking_id="booking-123",
            public_ticket_code="ticket-code-456",
            issued_at=datetime.now(timezone.utc),
            secret="too-short",
        )


def test_ticket_verifier_fails_closed_without_strong_secret():
    assert not verify_signed_qr_payload("{}", "too-short")


def test_ticket_scan_endpoint_is_registered():
    from app.api.v1.router import api_router

    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/tickets/scan", ("POST",)) in routes


def test_signed_qr_rejects_wrong_signing_secret():
    payload = build_signed_qr_payload(
        booking_id="booking-123",
        public_ticket_code="ticket-code-456",
        issued_at=datetime(2026, 12, 4, tzinfo=timezone.utc),
        secret=SECRET,
    )
    assert not verify_signed_qr_payload(payload, "different-secret-that-is-long-enough-123")


def test_driver_and_operator_dashboard_routes_are_registered():
    from app.api.v1.router import api_router

    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/crew/driver/trips", ("GET",)) in routes
    assert ("/crew/operator/overview", ("GET",)) in routes


def test_ticket_list_repairs_paid_confirmed_booking_without_a_ticket(monkeypatch):
    import asyncio

    from app.api.v1.routes import tickets as ticket_routes

    monkeypatch.setattr(ticket_routes.settings, "ticket_signing_secret", SECRET)
    issued = []

    async def fake_issue_ticket(session, *, booking_id, signing_secret):
        issued.append((booking_id, signing_secret))
        return {"id": "new-ticket"}

    monkeypatch.setattr(ticket_routes, "issue_ticket_for_confirmed_booking", fake_issue_ticket)

    class Result:
        def __init__(self, rows=None):
            self.rows = rows or []

        def mappings(self):
            return self

        def all(self):
            return self.rows

    class Session:
        def __init__(self):
            self.calls = []
            self.commits = 0
            self.rollbacks = 0

        async def execute(self, statement, params=None):
            sql = str(statement)
            self.calls.append((sql, params or {}))
            if "select b.id::text as booking_id" in sql:
                return Result([{"booking_id": "paid-booking"}])
            if "from public.tickets t" in sql:
                return Result([{"id": "new-ticket", "booking_status": "confirmed", "payment_method": "wallet"}])
            raise AssertionError(sql)

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = Session()
    result = asyncio.run(ticket_routes.list_my_tickets(
        user={"user_id": "passenger-owner"},
        session=session,
    ))

    assert result["items"][0]["id"] == "new-ticket"
    assert issued == [("paid-booking", SECRET)]
    assert "p.status::text = 'succeeded'" in session.calls[0][0]
    assert "wj.reference_type = 'booking_payment'" in session.calls[0][0]
    assert session.commits == 1
    assert session.rollbacks == 0


def test_passenger_discovery_and_seat_routes_are_registered():
    from app.api.v1.router import api_router

    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/transport/cities", ("GET",)) in routes
    assert ("/bookings/trips/{trip_id}/seats", ("GET",)) in routes
    assert ("/bookings/me", ("GET",)) in routes
    assert ("/tickets/me", ("GET",)) in routes


def test_driver_trip_operations_routes_are_registered():
    from app.api.v1.router import api_router

    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/crew/driver/trips/{trip_id}/manifest", ("GET",)) in routes
    assert ("/crew/driver/trips/{trip_id}/status", ("PATCH",)) in routes


def test_driver_trip_status_change_rejects_invalid_status():
    from pydantic import ValidationError
    from app.api.v1.routes.crew import DriverTripStatusChange

    # Pydantic validates shape; the endpoint's explicit allowlist rejects
    # otherwise well-formed but unsupported transitions.
    with pytest.raises(ValidationError):
        DriverTripStatusChange(status="")


def test_ticket_scan_locks_trip_row_against_concurrent_cancellation(monkeypatch):
    import asyncio

    from app.api.v1.routes import tickets as ticket_routes

    monkeypatch.setattr(ticket_routes.settings, "ticket_signing_secret", SECRET)
    monkeypatch.setattr(ticket_routes, "verify_signed_qr_payload", lambda payload, secret: True)

    booking_id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    ticket_id = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
    trip_id = "cccccccc-cccc-cccc-cccc-cccccccccccc"
    ticket_code = "ETB-TEST-0001"
    qr_payload = json.dumps({"claims": {"booking_id": booking_id, "ticket_code": ticket_code}})

    class Result:
        def __init__(self, row=None):
            self.row = row

        def mappings(self):
            return self

        def first(self):
            return self.row

    class ScanSession:
        def __init__(self, vehicle_status="verified"):
            self.vehicle_status = vehicle_status
            self.lock_query = ""
            self.commits = 0
            self.rollbacks = 0
            self.write_queries = []

        async def execute(self, statement, params=None):
            sql = str(statement)
            if "from public.tickets t" in sql:
                self.lock_query = sql
                return Result({
                    "ticket_id": ticket_id,
                    "booking_id": booking_id,
                    "public_ticket_code": ticket_code,
                    "qr_payload": qr_payload,
                    "revoked_at": None,
                    "booking_status": "confirmed",
                    "trip_id": trip_id,
                    "trip_status": "boarding",
                    "driver_user_id": "driver-test",
                    "vehicle_status": self.vehicle_status,
                    "operator_owner_user_id": None,
                })
            if "select id from public.ticket_scans" in sql:
                return Result()
            self.write_queries.append(sql)
            return Result()

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = ScanSession()
    request = ticket_routes.TicketScanRequest(qr_payload=qr_payload, device_id="test-device")
    result = asyncio.run(ticket_routes.scan_ticket(
        request,
        {"user_id": "driver-test", "roles": ["driver"]},
        session,
    ))

    assert result["result"] == "accepted"
    assert "join public.bus_trips bt" in session.lock_query.lower()
    assert "join public.vehicles v" in session.lock_query.lower()
    assert "for update of t, b, bt, v" in session.lock_query.lower()
    assert session.commits == 1
    assert session.rollbacks == 0
    assert len(session.write_queries) == 2


@pytest.mark.asyncio
async def test_ticket_scan_rejects_unverified_vehicle(monkeypatch):
    from app.api.v1.routes import tickets as ticket_routes

    monkeypatch.setattr(ticket_routes.settings, "ticket_signing_secret", SECRET)
    monkeypatch.setattr(ticket_routes, "verify_signed_qr_payload", lambda payload, secret: True)

    booking_id = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
    ticket_code = "ETB-TEST-0002"
    qr_payload = json.dumps({"claims": {"booking_id": booking_id, "ticket_code": ticket_code}})

    class Result:
        def __init__(self, row=None):
            self.row = row

        def mappings(self):
            return self

        def first(self):
            return self.row

    class UnverifiedVehicleSession:
        def __init__(self):
            self.commits = 0
            self.writes = []

        async def execute(self, statement, params=None):
            sql = str(statement)
            if "from public.tickets t" in sql:
                return Result({
                    "ticket_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
                    "booking_id": booking_id,
                    "public_ticket_code": ticket_code,
                    "qr_payload": qr_payload,
                    "revoked_at": None,
                    "booking_status": "confirmed",
                    "trip_id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
                    "trip_status": "boarding",
                    "driver_user_id": "driver-test",
                    "vehicle_status": "maintenance",
                    "operator_owner_user_id": None,
                })
            self.writes.append(sql)
            return Result()

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            raise AssertionError("Rejected vehicle scan should be recorded, not rolled back")

    session = UnverifiedVehicleSession()
    result = await ticket_routes.scan_ticket(
        ticket_routes.TicketScanRequest(qr_payload=qr_payload, device_id="test-device"),
        {"user_id": "driver-test", "roles": ["driver"]},
        session,
    )

    assert result["result"] == "rejected"
    assert result["reason"] == "vehicle_not_verified"
    assert session.commits == 1
    assert len(session.writes) == 1

@pytest.mark.asyncio
async def test_passenger_ticket_http_routes_scope_reads_to_authenticated_owner():
    """Exercise the real FastAPI ticket routes and assert owner scoping reaches SQL."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes.tickets import router as tickets_router
    from app.core.auth import require_current_user
    from app.core.db import get_session

    ticket_id = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"

    class QueryResult:
        def mappings(self):
            return self

        def all(self):
            return []

        def first(self):
            return None

    class OwnerScopeSession:
        def __init__(self):
            self.queries = []

        async def execute(self, statement, params):
            self.queries.append((str(statement), params))
            return QueryResult()

        async def commit(self):
            pass

        async def rollback(self):
            pass

    session = OwnerScopeSession()
    app = FastAPI()
    app.include_router(tickets_router, prefix="/tickets")

    async def current_user_override():
        return {
            "user_id": "passenger-owner-a",
            "account_status": "active",
            "roles": ["passenger"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = current_user_override
    app.dependency_overrides[get_session] = session_override

    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        list_response = await client.get("/tickets/me")
        detail_response = await client.get(f"/tickets/{ticket_id}")

    assert list_response.status_code == 200
    assert detail_response.status_code == 404
    assert len(session.queries) == 3

    repair_sql, repair_params = session.queries[0]
    list_sql, list_params = session.queries[1]
    detail_sql, detail_params = session.queries[2]
    assert "not exists" in repair_sql.lower()
    assert repair_params == {"user_id": "passenger-owner-a"}
    assert "where b.passenger_user_id = :user_id" in list_sql.lower()
    assert "and b.passenger_user_id = :user_id" in detail_sql.lower()
    assert list_params == {"user_id": "passenger-owner-a"}
    assert detail_params == {
        "ticket_id": ticket_id,
        "user_id": "passenger-owner-a",
    }



def test_passenger_ticket_list_contains_verified_receipt_payment_details():
    import asyncio

    from app.api.v1.routes.tickets import list_my_tickets

    class MappingResult:
        def __init__(self, rows):
            self.rows = rows

        def mappings(self):
            return self

        def all(self):
            return self.rows

    class Session:
        def __init__(self):
            self.sql = []

        async def execute(self, statement, params=None):
            sql = str(statement)
            self.sql.append(sql)
            if "select b.id::text as booking_id" in sql:
                return MappingResult([])
            return MappingResult([{
                "booking_id": "booking-test",
                "booking_status": "confirmed",
                "payment_method": "wallet",
                "amount_minor": 25000,
                "currency": "ETB",
            }])

        async def commit(self):
            pass

        async def rollback(self):
            pass

    session = Session()
    result = asyncio.run(list_my_tickets(user={"user_id": "passenger-test"}, session=session))

    assert result["items"][0]["payment_method"] == "wallet"
    assert "public.wallet_journals" in session.sql[0]
    assert "public.bank_transfer_submissions" in session.sql[1]
    assert "wallet_payment.id::text" in session.sql[1]
    assert "wallet_payment.created_at" in session.sql[1]
    assert "successful_payment.provider_reference" in session.sql[1]
    assert "public.profiles" in session.sql[1]
    assert "b.status::text = 'confirmed'" in session.sql[1]
