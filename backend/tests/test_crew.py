from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes.crew import DriverTripStatusChange, change_driver_trip_status


TRIP_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")


class MappingResult:
    def __init__(self, row):
        self.row = row

    def mappings(self):
        return self

    def first(self):
        return self.row

    def all(self):
        return []


class StatusSession:
    def __init__(self, current):
        self.current = current
        self.calls = []
        self.committed = False
        self.rolled_back = False

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if sql.lstrip().startswith("select id::text as id, status::text as status"):
            return MappingResult({"id": str(TRIP_ID), "status": self.current})
        return MappingResult(None)

    async def commit(self):
        self.committed = True

    async def rollback(self):
        self.rolled_back = True


@pytest.mark.asyncio
async def test_driver_can_advance_assigned_trip_and_action_is_audited():
    session = StatusSession("scheduled")
    result = await change_driver_trip_status(
        TRIP_ID,
        DriverTripStatusChange(status="boarding"),
        user={"user_id": "driver-1", "roles": ["driver"]},
        session=session,
    )
    assert result["previous_status"] == "scheduled"
    assert result["status"] == "boarding"
    assert session.committed
    assert any("driver.trip.status_changed" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_driver_cannot_skip_trip_lifecycle_state():
    session = StatusSession("scheduled")
    with pytest.raises(HTTPException) as error:
        await change_driver_trip_status(
            TRIP_ID,
            DriverTripStatusChange(status="completed"),
            user={"user_id": "driver-1", "roles": ["driver"]},
            session=session,
        )
    assert error.value.status_code == 409
    assert session.rolled_back
    assert not session.committed


@pytest.mark.asyncio
async def test_driver_trip_status_update_is_idempotent_for_current_state():
    session = StatusSession("boarding")
    result = await change_driver_trip_status(
        TRIP_ID,
        DriverTripStatusChange(status="boarding"),
        user={"user_id": "driver-1", "roles": ["driver"]},
        session=session,
    )
    assert result["unchanged"] is True
    assert session.committed
    assert not any("update public.bus_trips" in sql for sql, _ in session.calls)


class ListMappingResult:
    def __init__(self, rows):
        self.rows = rows

    def mappings(self):
        return self

    def first(self):
        return self.rows[0] if self.rows else None

    def all(self):
        return self.rows


class OperatorManifestSession:
    def __init__(self):
        self.calls = []

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if "select t.id::text as trip_id" in sql:
            return ListMappingResult([{
                "trip_id": str(TRIP_ID), "trip_status": "boarding",
                "departure_at": None, "arrival_estimate_at": None,
                "plate_number": "AA-12345", "vehicle_type": "bus",
                "seat_capacity": 45, "operator_name": "Test Operator",
                "driver_name": "Test Driver", "origin_city": "Addis Ababa",
                "destination_city": "Dessie",
            }])
        return ListMappingResult([{
            "booking_id": "booking-1", "passenger_name": "Passenger",
            "passenger_phone": "+251900000000", "seat_code": "A1",
            "public_ticket_code": "TICKET-1", "ticket_status": "boarded",
            "boarded_at": None,
        }])


@pytest.mark.asyncio
async def test_operator_manifest_is_scoped_to_operator_owned_vehicle_and_counts_boarding():
    from app.api.v1.routes.crew import get_operator_trip_manifest

    session = OperatorManifestSession()
    result = await get_operator_trip_manifest(
        TRIP_ID,
        user={"user_id": "operator-owner", "roles": ["operator"]},
        session=session,
    )

    assert result["total_confirmed"] == 1
    assert result["boarded"] == 1
    assert result["passengers"][0]["seat_code"] == "A1"
    ownership_sql = session.calls[0][0]
    assert "op.owner_user_id = :user_id" in ownership_sql
    assert session.calls[0][1]["user_id"] == "operator-owner"
    passenger_sql, passenger_params = session.calls[1]
    assert "owned_operator.owner_user_id = :user_id" in passenger_sql
    assert passenger_params == {"trip_id": str(TRIP_ID), "user_id": "operator-owner"}


@pytest.mark.asyncio
async def test_driver_manifest_rechecks_assignment_in_passenger_query():
    from app.api.v1.routes.crew import get_driver_trip_manifest

    class DriverManifestSession:
        def __init__(self):
            self.calls = []

        async def execute(self, statement, params):
            sql = str(statement)
            self.calls.append((sql, params))
            if "select t.id::text as trip_id" in sql:
                return ListMappingResult([{
                    "trip_id": str(TRIP_ID), "trip_status": "boarding",
                    "departure_at": None, "origin_city": "Addis Ababa",
                    "destination_city": "Dessie",
                }])
            return ListMappingResult([])

    session = DriverManifestSession()
    result = await get_driver_trip_manifest(
        TRIP_ID,
        user={"user_id": "driver-owner", "roles": ["driver"]},
        session=session,
    )

    assert result["passengers"] == []
    assert "assigned_trip.driver_user_id = :user_id" in session.calls[1][0]
    assert session.calls[1][1] == {"trip_id": str(TRIP_ID), "user_id": "driver-owner"}


class LocationRateLimitSession:
    def __init__(self, rate_limited: bool):
        self.rate_limited = rate_limited
        self.calls = []
        self.committed = False
        self.rolled_back = False

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if "select id::text as id, status::text as status" in sql:
            return MappingResult({"id": str(TRIP_ID), "status": "in_progress"})
        if "select exists (" in sql and "trip_location_updates" in sql:
            return MappingResult({"rate_limited": self.rate_limited})
        return MappingResult({"id": "location-1", "recorded_at": None})

    async def commit(self):
        self.committed = True

    async def rollback(self):
        self.rolled_back = True


@pytest.mark.asyncio
async def test_driver_location_is_rate_limited_to_one_update_per_five_seconds():
    from datetime import datetime, timezone
    from app.api.v1.routes.crew import DriverLocationUpdate, report_driver_location

    session = LocationRateLimitSession(rate_limited=True)
    with pytest.raises(HTTPException) as error:
        await report_driver_location(
            TRIP_ID,
            DriverLocationUpdate(
                latitude=9.03, longitude=38.74,
                captured_at=datetime.now(timezone.utc),
            ),
            user={"user_id": "driver-1", "roles": ["driver"]},
            session=session,
        )

    assert error.value.status_code == 429
    assert session.rolled_back
    assert not session.committed
    assert not any("insert into public.trip_location_updates" in sql for sql, _ in session.calls)


class OperatorSchedulingSession:
    def __init__(self, eligible=True, seat_capacity=2):
        from datetime import datetime, timezone

        self.eligible = eligible
        self.seat_capacity = seat_capacity
        self.calls = []
        self.committed = False
        self.created_at = datetime(2026, 12, 23, 9, 0, tzinfo=timezone.utc)

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if "select r.id as route_id, v.id as vehicle_id" in sql:
            row = {
                "route_id": "route-1", "vehicle_id": "vehicle-1",
                "operator_id": "operator-1", "seat_capacity": self.seat_capacity,
                "active_operator_id": "operator-1", "driver_user_id": "driver-1",
            } if self.eligible else None
            return OneOrNoneResult(row)
        if "insert into public.bus_trips" in sql:
            return OneOrNoneResult({
                "id": "trip-1", "route_id": "route-1", "vehicle_id": "vehicle-1",
                "driver_user_id": "driver-1", "departure_at": self.created_at,
                "arrival_estimate_at": None, "fare_minor": 12500,
                "currency": "ETB", "status": "scheduled",
            })
        return OneOrNoneResult(None)

    async def commit(self):
        self.committed = True

    async def rollback(self):
        self.rolled_back = True


class OneOrNoneResult:
    def __init__(self, row):
        self.row = row

    def mappings(self):
        return self

    def one_or_none(self):
        return self.row

    def one(self):
        assert self.row is not None
        return self.row


def _operator_trip_payload(**overrides):
    from datetime import datetime, timezone
    from app.api.v1.routes.crew import OperatorTripCreate

    values = {
        "route_id": UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        "vehicle_id": UUID("cccccccc-cccc-cccc-cccc-cccccccccccc"),
        "driver_user_id": UUID("dddddddd-dddd-dddd-dddd-dddddddddddd"),
        "departure_at": datetime(2026, 12, 24, 8, 0, tzinfo=timezone.utc),
        "arrival_estimate_at": None,
        "fare_minor": 12500,
        "seat_codes": ["A1", "A2"],
    }
    values.update(overrides)
    return OperatorTripCreate(**values)


@pytest.mark.asyncio
async def test_operator_trip_creation_persists_trip_seats_and_audit_log():
    from app.api.v1.routes.crew import create_operator_trip

    session = OperatorSchedulingSession()
    result = await create_operator_trip(
        _operator_trip_payload(),
        user={"user_id": "operator-owner", "roles": ["operator"]},
        session=session,
    )

    assert result["id"] == "trip-1"
    assert result["seat_count"] == 2
    assert result["status"] == "scheduled"
    assert session.committed
    assert sum("insert into public.trip_seats" in sql for sql, _ in session.calls) == 2
    assert any("operator.trip.created" in sql for sql, _ in session.calls)
    eligibility_sql, eligibility_params = session.calls[0]
    assert "op.owner_user_id = :user_id" in eligibility_sql
    assert eligibility_params["user_id"] == "operator-owner"


@pytest.mark.asyncio
async def test_operator_trip_creation_rejects_naive_departure_before_database_write():
    from datetime import datetime
    from app.api.v1.routes.crew import create_operator_trip

    session = OperatorSchedulingSession()
    with pytest.raises(HTTPException) as error:
        await create_operator_trip(
            _operator_trip_payload(departure_at=datetime(2026, 12, 24, 8, 0)),
            user={"user_id": "operator-owner", "roles": ["operator"]},
            session=session,
        )

    assert error.value.status_code == 422
    assert session.calls == []
    assert not session.committed


@pytest.mark.asyncio
async def test_operator_trip_creation_rejects_duplicate_seat_codes():
    from app.api.v1.routes.crew import create_operator_trip

    session = OperatorSchedulingSession()
    with pytest.raises(HTTPException) as error:
        await create_operator_trip(
            _operator_trip_payload(seat_codes=["A1", "A1"]),
            user={"user_id": "operator-owner", "roles": ["operator"]},
            session=session,
        )

    assert error.value.status_code == 422
    assert session.calls == []
    assert not session.committed


@pytest.mark.asyncio
async def test_operator_trip_creation_rejects_unowned_or_ineligible_assets():
    from app.api.v1.routes.crew import create_operator_trip

    session = OperatorSchedulingSession(eligible=False)
    with pytest.raises(HTTPException) as error:
        await create_operator_trip(
            _operator_trip_payload(),
            user={"user_id": "operator-owner", "roles": ["operator"]},
            session=session,
        )

    assert error.value.status_code == 422
    assert len(session.calls) == 1
    assert not any("insert into public.bus_trips" in sql for sql, _ in session.calls)
    assert not session.committed


@pytest.mark.asyncio
async def test_operator_trip_creation_requires_exact_vehicle_seat_capacity():
    from app.api.v1.routes.crew import create_operator_trip

    session = OperatorSchedulingSession(seat_capacity=3)
    with pytest.raises(HTTPException) as error:
        await create_operator_trip(
            _operator_trip_payload(),
            user={"user_id": "operator-owner", "roles": ["operator"]},
            session=session,
        )

    assert error.value.status_code == 422
    assert len(session.calls) == 1
    assert not session.committed
