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
