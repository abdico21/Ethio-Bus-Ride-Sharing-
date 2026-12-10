from datetime import datetime, timezone, timedelta
from uuid import UUID

import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes.crew import (
    DriverLocationUpdate,
    report_driver_location,
    get_passenger_trip_tracking,
    get_operator_trip_location,
)

TRIP_ID = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
BOOKING_ID = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")


class Result:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return self

    def first(self):
        return self.row


class LocationSession:
    def __init__(self, trip=None, inserted=None, tracking=None, rate_limited=False):
        self.trip = trip
        self.inserted = inserted
        self.tracking = tracking
        self.rate_limited = rate_limited
        self.calls = []
        self.committed = False
        self.rolled_back = False

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if "for update" in sql:
            return Result(self.trip)
        if "select exists" in sql and "trip_location_updates" in sql:
            return Result({"rate_limited": self.rate_limited})
        if "insert into public.trip_location_updates" in sql:
            return Result(self.inserted)
        return Result(self.tracking)

    async def commit(self):
        self.committed = True

    async def rollback(self):
        self.rolled_back = True


def valid_location(**changes):
    payload = {
        "latitude": 9.03,
        "longitude": 38.74,
        "accuracy_m": 8.0,
        "speed_mps": 12.0,
        "bearing_degrees": 90.0,
        "captured_at": datetime.now(timezone.utc),
    }
    payload.update(changes)
    return DriverLocationUpdate(**payload)


@pytest.mark.asyncio
async def test_assigned_driver_can_report_fresh_location_during_trip():
    session = LocationSession(
        trip={"id": str(TRIP_ID), "status": "in_progress"},
        inserted={"id": "location-1", "recorded_at": datetime.now(timezone.utc)},
    )
    result = await report_driver_location(
        TRIP_ID, valid_location(),
        user={"user_id": "driver-1", "roles": ["driver"]}, session=session,
    )
    assert result["accepted"] is True
    assert session.committed
    assert session.calls[2][1]["driver"] == "driver-1"
    assert "interval '5 seconds'" in session.calls[1][0]


@pytest.mark.asyncio
async def test_driver_location_is_rate_limited_within_five_seconds():
    session = LocationSession(
        trip={"id": str(TRIP_ID), "status": "in_progress"},
        rate_limited=True,
    )
    with pytest.raises(HTTPException) as error:
        await report_driver_location(
            TRIP_ID, valid_location(),
            user={"user_id": "driver-1", "roles": ["driver"]}, session=session,
        )
    assert error.value.status_code == 429
    assert session.rolled_back
    assert not session.committed
    assert not any("insert into public.trip_location_updates" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_driver_location_rejected_outside_active_trip_states():
    session = LocationSession(trip={"id": str(TRIP_ID), "status": "scheduled"})
    with pytest.raises(HTTPException) as error:
        await report_driver_location(
            TRIP_ID, valid_location(),
            user={"user_id": "driver-1", "roles": ["driver"]}, session=session,
        )
    assert error.value.status_code == 409
    assert session.rolled_back


@pytest.mark.asyncio
async def test_driver_cannot_report_location_for_unassigned_trip():
    session = LocationSession(trip=None)
    with pytest.raises(HTTPException) as error:
        await report_driver_location(
            TRIP_ID, valid_location(),
            user={"user_id": "driver-1", "roles": ["driver"]}, session=session,
        )
    assert error.value.status_code == 404
    assert session.rolled_back


@pytest.mark.asyncio
async def test_stale_driver_location_is_rejected():
    session = LocationSession(trip={"id": str(TRIP_ID), "status": "in_progress"})
    with pytest.raises(HTTPException) as error:
        await report_driver_location(
            TRIP_ID, valid_location(captured_at=datetime.now(timezone.utc) - timedelta(minutes=11)),
            user={"user_id": "driver-1", "roles": ["driver"]}, session=session,
        )
    assert error.value.status_code == 422
    assert not session.calls


def test_location_payload_rejects_invalid_coordinates_and_timezone_naive_timestamp():
    with pytest.raises(ValidationError):
        valid_location(latitude=91)
    with pytest.raises(HTTPException) as error:
        # The endpoint performs the explicit timezone check before database access.
        import asyncio
        asyncio.run(report_driver_location(
            TRIP_ID, valid_location(captured_at=datetime.now()),
            user={"user_id": "driver-1", "roles": ["driver"]},
            session=LocationSession(),
        ))
    assert error.value.status_code == 422


@pytest.mark.asyncio
async def test_passenger_tracking_query_is_scoped_to_own_confirmed_booking():
    session = LocationSession(tracking={
        "booking_id": str(BOOKING_ID), "trip_id": str(TRIP_ID),
        "trip_status": "in_progress", "latitude": 9.03, "longitude": 38.74,
        "location_recorded_at": datetime.now(timezone.utc),
        "arrival_estimate_at": None,
    })
    result = await get_passenger_trip_tracking(
        BOOKING_ID, user={"user_id": "passenger-1", "roles": ["passenger"]}, session=session,
    )
    sql, params = session.calls[0]
    assert "b.passenger_user_id = :user_id" in sql
    assert "b.status = 'confirmed'" in sql
    assert params["user_id"] == "passenger-1"
    assert result["location_is_fresh"] is True


@pytest.mark.asyncio
async def test_operator_location_query_is_scoped_to_operator_owner():
    session = LocationSession(tracking={
        "trip_id": str(TRIP_ID), "trip_status": "in_progress",
        "latitude": 9.03, "longitude": 38.74,
        "recorded_at": datetime.now(timezone.utc),
    })
    result = await get_operator_trip_location(
        TRIP_ID, user={"user_id": "operator-1", "roles": ["operator"]}, session=session,
    )
    sql, params = session.calls[0]
    assert "op.owner_user_id = :user_id" in sql
    assert params["user_id"] == "operator-1"
    assert result["location_is_fresh"] is True
