import pytest
from fastapi import HTTPException
from uuid import UUID

from app.api.v1.routes import bookings


class FakeMappings:
    def __init__(self, row=None):
        self.row = row

    def one_or_none(self):
        return self.row


class FakeResult:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return FakeMappings(self.row)


class FakeSession:
    def __init__(self, row=None):
        self.row = row
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return FakeResult(self.row)

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


TRIP_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
SEAT_ID = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
USER_ID = "cccccccc-cccc-cccc-cccc-cccccccccccc"
KEY = "booking-idempotency-001"


def existing_booking():
    return {
        "id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
        "trip_id": TRIP_ID,
        "seat_id": SEAT_ID,
        "status": "pending",
        "amount_minor": 25000,
        "currency": "ETB",
        "created_at": "2026-12-09T10:00:00+00:00",
    }


@pytest.mark.asyncio
async def test_booking_retry_with_same_key_and_payload_returns_existing_booking():
    row = existing_booking()
    session = FakeSession(row)

    result = await bookings.create_booking(
        bookings.BookingCreate(trip_id=TRIP_ID, seat_id=SEAT_ID),
        {"user_id": USER_ID, "roles": ["passenger"]},
        session,
        KEY,
    )

    assert result == row
    assert len(session.calls) == 1
    assert "passenger_user_id = :user_id and idempotency_key = :key" in session.calls[0][0]
    assert session.calls[0][1] == {"user_id": USER_ID, "key": KEY}
    assert session.commits == 0
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_booking_idempotency_key_cannot_be_reused_for_another_seat():
    row = existing_booking()
    session = FakeSession(row)
    other_seat = UUID("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")

    with pytest.raises(HTTPException) as error:
        await bookings.create_booking(
            bookings.BookingCreate(trip_id=TRIP_ID, seat_id=other_seat),
            {"user_id": USER_ID, "roles": ["passenger"]},
            session,
            KEY,
        )

    assert error.value.status_code == 409
    assert error.value.detail == "Idempotency-Key was already used for a different booking"
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_booking_create_requires_idempotency_key_header_contract():
    from inspect import signature

    parameter = signature(bookings.create_booking).parameters["idempotency_key"]
    assert parameter.default.alias == "Idempotency-Key"
    constraints = parameter.default.metadata
    assert any(getattr(item, "min_length", None) == 8 for item in constraints)
    assert any(getattr(item, "max_length", None) == 128 for item in constraints)

@pytest.mark.asyncio
async def test_passenger_booking_and_reminder_http_routes_scope_queries_to_owner():
    """Verify passenger booking and reminder lists enforce owner scope over HTTP."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes.bookings import router as bookings_router
    from app.core.auth import require_current_user
    from app.core.db import get_session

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

    session = OwnerScopeSession()
    app = FastAPI()
    app.include_router(bookings_router, prefix="/bookings")

    async def current_user_override():
        return {
            "user_id": USER_ID,
            "account_status": "active",
            "roles": ["passenger"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = current_user_override
    app.dependency_overrides[get_session] = session_override

    transport = httpx.ASGITransport(app=app)
    async with httpx.AsyncClient(transport=transport, base_url="http://test") as client:
        bookings_response = await client.get("/bookings/me")
        reminders_response = await client.get("/bookings/me/reminders")

    assert bookings_response.status_code == 200
    assert reminders_response.status_code == 200
    assert len(session.queries) == 2

    bookings_sql, bookings_params = session.queries[0]
    reminders_sql, reminders_params = session.queries[1]
    assert "where b.passenger_user_id = :user_id" in bookings_sql.lower()
    assert "where r.passenger_user_id = :user_id" in reminders_sql.lower()
    assert "and b.passenger_user_id = :user_id" in reminders_sql.lower()
    assert bookings_params["user_id"] == USER_ID
    assert reminders_params["user_id"] == USER_ID

@pytest.mark.asyncio
async def test_passenger_tracking_and_operator_location_http_routes_scope_to_owner():
    """Exercise tracking endpoints through FastAPI and assert their owner predicates."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes.crew import router as crew_router
    from app.core.auth import require_current_user
    from app.core.db import get_session

    booking_id = UUID("dddddddd-dddd-dddd-dddd-dddddddddddd")
    trip_id = UUID("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")

    class MappingResult:
        def __init__(self, row):
            self.row = row

        def first(self):
            return self.row

    class Result:
        def __init__(self, row):
            self.row = row

        def mappings(self):
            return MappingResult(self.row)

    class Session:
        def __init__(self):
            self.calls = []

        async def execute(self, statement, params):
            self.calls.append((str(statement), params))
            return Result({
                "booking_id": str(booking_id),
                "trip_id": str(trip_id),
                "trip_status": "in_progress",
                "location_is_fresh": True,
            })

    session = Session()
    app = FastAPI()
    app.include_router(crew_router, prefix="/crew")

    async def user_override():
        return {
            "user_id": USER_ID,
            "account_status": "active",
            "roles": ["passenger", "operator"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = user_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        passenger = await client.get(f"/crew/passenger/bookings/{booking_id}/tracking")
        operator = await client.get(f"/crew/operator/trips/{trip_id}/location")

    assert passenger.status_code == 200
    assert operator.status_code == 200
    assert len(session.calls) == 2

    passenger_sql, passenger_params = session.calls[0]
    operator_sql, operator_params = session.calls[1]
    assert "b.passenger_user_id = :user_id" in passenger_sql.lower()
    assert "b.status = 'confirmed'" in passenger_sql.lower()
    assert passenger_params == {"booking_id": str(booking_id), "user_id": USER_ID}
    assert "op.owner_user_id = :user_id" in operator_sql.lower()
    assert operator_params == {"trip_id": str(trip_id), "user_id": USER_ID}


@pytest.mark.asyncio
async def test_driver_and_operator_manifests_http_routes_scope_to_owner():
    """Exercise both crew manifest routes and verify owner filters over HTTP."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes.crew import router as crew_router
    from app.core.auth import require_current_user
    from app.core.db import get_session

    trip_id = UUID("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")

    class MappingRows:
        def __init__(self, rows):
            self.rows = rows

        def first(self):
            return self.rows[0] if self.rows else None

        def all(self):
            return self.rows

    class Result:
        def __init__(self, rows):
            self.rows = rows

        def mappings(self):
            return MappingRows(self.rows)

    class Session:
        def __init__(self):
            self.calls = []

        async def execute(self, statement, params):
            self.calls.append((str(statement), params))
            if len(self.calls) % 2:
                return Result([{
                    "trip_id": str(trip_id),
                    "trip_status": "boarding",
                    "departure_at": "2026-12-11T08:00:00+00:00",
                    "origin_city": "Dessie",
                    "destination_city": "Addis Ababa",
                }])
            return Result([])

    session = Session()
    app = FastAPI()
    app.include_router(crew_router, prefix="/crew")

    async def user_override():
        return {
            "user_id": USER_ID,
            "account_status": "active",
            "roles": ["driver", "operator"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = user_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        driver = await client.get(f"/crew/driver/trips/{trip_id}/manifest")
        operator = await client.get(f"/crew/operator/trips/{trip_id}/manifest")

    assert driver.status_code == 200
    assert operator.status_code == 200
    assert len(session.calls) == 4

    driver_trip_sql, driver_trip_params = session.calls[0]
    driver_passengers_sql, driver_passengers_params = session.calls[1]
    operator_trip_sql, operator_trip_params = session.calls[2]
    operator_passengers_sql, operator_passengers_params = session.calls[3]

    assert "t.driver_user_id = :user_id" in driver_trip_sql.lower()
    assert driver_trip_params == {"trip_id": str(trip_id), "user_id": USER_ID}
    assert "assigned_trip.driver_user_id = :user_id" in driver_passengers_sql.lower()
    assert driver_passengers_params == {"trip_id": str(trip_id), "user_id": USER_ID}
    assert "op.owner_user_id = :user_id" in operator_trip_sql.lower()
    assert operator_trip_params == {"trip_id": str(trip_id), "user_id": USER_ID}
    assert "owned_operator.owner_user_id = :user_id" in operator_passengers_sql.lower()
    assert operator_passengers_params == {"trip_id": str(trip_id), "user_id": USER_ID}


@pytest.mark.asyncio
async def test_passenger_without_operator_ownership_cannot_call_ticket_scan_http_route():
    """The ticket-scan route rejects passenger accounts that do not own an operator organization."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes.tickets import router as tickets_router
    from app.core.auth import require_current_user

    app = FastAPI()
    app.include_router(tickets_router, prefix="/tickets")
    session_calls = []

    class OwnershipResult:
        def mappings(self):
            return self

        def one(self):
            return {"is_operator_owner": False}

    class OwnershipSession:
        async def execute(self, statement, params):
            session_calls.append((str(statement), params))
            return OwnershipResult()

    session = OwnershipSession()

    async def passenger_override():
        return {
            "user_id": USER_ID,
            "account_status": "active",
            "roles": ["passenger"],
        }

    async def session_override():
        return session

    from app.core.db import get_session
    app.dependency_overrides[require_current_user] = passenger_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        response = await client.post(
            "/tickets/scan",
            json={"qr_payload": "x" * 32, "device_id": "test-device"},
        )

    assert response.status_code == 403
    assert "not assigned as a driver or operator owner" in response.json()["detail"]
    assert len(session_calls) == 1
    assert "owner_user_id = :user_id" in session_calls[0][0]
    assert session_calls[0][1] == {"user_id": USER_ID}


@pytest.mark.parametrize("role", ["driver", "operator"])
@pytest.mark.asyncio
async def test_ticket_scan_rejects_crew_member_not_assigned_to_trip_http(role, monkeypatch):
    """A valid QR is still denied when the caller does not own the trip."""
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes import tickets
    from app.core.auth import require_current_user
    from app.core.db import get_session

    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", "s" * 32)
    monkeypatch.setattr(tickets, "verify_signed_qr_payload", lambda payload, secret: True)

    class MappingResult:
        def first(self):
            return {
                "ticket_id": "ticket-1",
                "booking_id": "booking-1",
                "public_ticket_code": "PUBLIC-1",
                "qr_payload": '{"claims":{"booking_id":"booking-1","ticket_code":"PUBLIC-1"}}',
                "revoked_at": None,
                "booking_status": "confirmed",
                "trip_id": "trip-1",
                "trip_status": "boarding",
                "driver_user_id": "another-driver",
                "vehicle_status": "verified",
                "operator_id": "operator-1",
                "operator_owner_user_id": "another-operator",
            }

    class Result:
        def mappings(self):
            return MappingResult()

    class Session:
        def __init__(self):
            self.calls = 0
            self.rollbacks = 0
            self.commits = 0

        async def execute(self, statement, params):
            self.calls += 1
            return Result()

        async def rollback(self):
            self.rollbacks += 1

        async def commit(self):
            self.commits += 1

    session = Session()
    app = FastAPI()
    app.include_router(tickets.router, prefix="/tickets")

    async def user_override():
        return {
            "user_id": USER_ID,
            "account_status": "active",
            "roles": [role],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = user_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        response = await client.post(
            "/tickets/scan",
            json={
                "qr_payload": '{"claims":{"booking_id":"booking-1","ticket_code":"PUBLIC-1"}}',
                "device_id": "test-device",
            },
        )

    assert response.status_code == 403
    assert response.json()["detail"] == "You are not assigned to this trip"
    assert session.calls == 1
    assert session.rollbacks == 1
    assert session.commits == 0
