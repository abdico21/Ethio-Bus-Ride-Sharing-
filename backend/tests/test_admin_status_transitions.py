"""Tests for admin status-change edge cases not covered by test_admin.py or test_trip_status.py.

Covers:
- change_vehicle_status: same-status no-op (early commit, no UPDATE)
- change_vehicle_status: vehicle not found (404)
- change_operator_status: same-status no-op
- change_operator_status: activating an operator skips the active-trips guard
- change_operator_status: operator not found (404)
- change_trip_status: same-status no-op (early commit, no UPDATE)
- change_trip_status: trip not found (404)
- change_trip_status: invalid/unsupported status (422, no DB access)
- create_route: origin and destination station must differ (422, no DB access)
- admin reference-data model validation: CityCreate, StationCreate, RouteCreate
"""
from uuid import UUID

import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes import admin


# ---------------------------------------------------------------------------
# Shared session helpers (same approach as test_admin_guards_and_validation.py)
# ---------------------------------------------------------------------------


class _Result:
    def __init__(self, row=None, scalar=None):
        self._row = row
        self._scalar = scalar

    def mappings(self):
        return self

    def one_or_none(self):
        return self._row

    def first(self):
        return self._row

    def scalar_one(self):
        return self._scalar

    def scalar(self):
        return self._scalar


class _Seq:
    """Pops rows in order for each execute call."""

    def __init__(self, rows: list):
        self._rows = list(rows)
        self.calls: list[tuple] = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        self.calls.append((str(statement), params or {}))
        row = self._rows.pop(0) if self._rows else None
        if isinstance(row, int):
            return _Result(scalar=row)
        return _Result(row=row)

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


ADMIN = {"user_id": "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"}
VEHICLE_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
OPERATOR_ID = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
TRIP_ID = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
ROUTE_ID = UUID("dddddddd-dddd-dddd-dddd-dddddddddddd")


# ---------------------------------------------------------------------------
# change_vehicle_status – same-status no-op
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_vehicle_status_change_to_same_status_is_idempotent():
    session = _Seq([
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "verified"},
    ])
    result = await admin.change_vehicle_status(
        VEHICLE_ID,
        admin.StatusChange(status="verified"),
        ADMIN,
        session,
    )
    assert result["status"] == "verified"
    assert session.commits == 1
    assert session.rollbacks == 0
    assert not any("update public.vehicles" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_vehicle_status_change_returns_404_when_vehicle_not_found():
    session = _Seq([None])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_vehicle_status(
            VEHICLE_ID,
            admin.StatusChange(status="verified"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 404
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_vehicle_status_change_rejects_unsupported_status_before_db_access():
    session = _Seq([])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_vehicle_status(
            VEHICLE_ID,
            admin.StatusChange(status="suspended"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 422
    assert session.calls == []


# ---------------------------------------------------------------------------
# change_operator_status – same-status no-op and "active" skips guard
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_operator_status_change_to_same_status_is_idempotent():
    session = _Seq([
        {"id": str(OPERATOR_ID), "display_name": "Acme Bus", "status": "active"},
    ])
    result = await admin.change_operator_status(
        OPERATOR_ID,
        admin.StatusChange(status="active"),
        ADMIN,
        session,
    )
    assert result["status"] == "active"
    assert session.commits == 1
    assert session.rollbacks == 0
    assert not any("update public.operators" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_operator_activation_does_not_query_active_trips():
    """Switching an operator TO 'active' must never check active trips."""
    session = _Seq([
        {"id": str(OPERATOR_ID), "display_name": "Acme Bus", "status": "suspended"},
        {"id": str(OPERATOR_ID), "display_name": "Acme Bus", "status": "active"},
        None,  # audit log
    ])
    result = await admin.change_operator_status(
        OPERATOR_ID,
        admin.StatusChange(status="active"),
        ADMIN,
        session,
    )
    assert result["status"] == "active"
    assert not any("count(*)" in sql for sql, _ in session.calls)
    assert session.commits == 1


@pytest.mark.asyncio
async def test_operator_status_change_returns_404_when_operator_not_found():
    session = _Seq([None])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_operator_status(
            OPERATOR_ID,
            admin.StatusChange(status="active"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 404
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_operator_status_change_rejects_unsupported_status_before_db_access():
    session = _Seq([])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_operator_status(
            OPERATOR_ID,
            admin.StatusChange(status="verified"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 422
    assert session.calls == []


# ---------------------------------------------------------------------------
# change_trip_status – same-status no-op, not found, invalid status
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_trip_status_change_to_same_status_is_idempotent():
    session = _Seq([{"status": "scheduled"}])
    result = await admin.change_trip_status(
        TRIP_ID,
        admin.StatusChange(status="scheduled"),
        ADMIN,
        session,
    )
    assert result["status"] == "scheduled"
    assert session.commits == 1
    assert session.rollbacks == 0
    assert not any("update public.bus_trips" in sql for sql, _ in session.calls)


@pytest.mark.asyncio
async def test_trip_status_change_returns_404_when_trip_not_found():
    session = _Seq([None])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_trip_status(
            TRIP_ID,
            admin.StatusChange(status="cancelled"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 404
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_trip_status_change_rejects_unsupported_status_before_db_access():
    session = _Seq([])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_trip_status(
            TRIP_ID,
            admin.StatusChange(status="verified"),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 422
    assert session.calls == []


@pytest.mark.asyncio
async def test_trip_status_forwards_to_boarding_from_scheduled():
    session = _Seq([
        {"status": "scheduled"},
        {"id": str(TRIP_ID), "status": "boarding"},
        None,  # audit log
    ])
    result = await admin.change_trip_status(
        TRIP_ID,
        admin.StatusChange(status="boarding"),
        ADMIN,
        session,
    )
    assert result["status"] == "boarding"
    assert session.commits == 1


# ---------------------------------------------------------------------------
# create_route – same-station guard (pure logic, no DB needed)
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_create_route_raises_422_when_origin_equals_destination():
    station_id = UUID("ffffffff-ffff-ffff-ffff-ffffffffffff")
    session = _Seq([])
    with pytest.raises(HTTPException) as exc_info:
        await admin.create_route(
            admin.RouteCreate(
                origin_station_id=station_id,
                destination_station_id=station_id,
            ),
            ADMIN,
            session,
        )
    assert exc_info.value.status_code == 422
    assert session.calls == []


# ---------------------------------------------------------------------------
# Reference-data model validation
# ---------------------------------------------------------------------------


def test_city_create_does_not_require_client_supplied_id():
    city = admin.CityCreate(name="Addis Ababa", region="Addis Ababa City")
    assert city.name == "Addis Ababa"
    assert city.country_code == "ET"
    assert city.region == "Addis Ababa City"
    assert not hasattr(city, "id")


def test_city_create_ignores_client_supplied_id():
    # City IDs are generated by PostgreSQL; clients cannot choose them.
    city = admin.CityCreate(id=0, name="Addis Ababa")
    assert not hasattr(city, "id")


def test_city_create_requires_two_char_uppercase_country_code():
    with pytest.raises(ValidationError):
        admin.CityCreate(name="Addis Ababa", country_code="eth")


def test_city_create_valid_accepts_optional_region():
    city = admin.CityCreate(name="Addis Ababa", region="Addis Ababa City")
    assert city.name == "Addis Ababa"
    assert city.country_code == "ET"
    assert city.region == "Addis Ababa City"


def test_station_create_requires_positive_city_id():
    with pytest.raises(ValidationError):
        admin.StationCreate(city_id=0, name="Main Terminal")


def test_station_create_rejects_latitude_out_of_range():
    with pytest.raises(ValidationError):
        admin.StationCreate(city_id=1, name="Station", latitude=91.0)


def test_station_create_rejects_longitude_out_of_range():
    with pytest.raises(ValidationError):
        admin.StationCreate(city_id=1, name="Station", longitude=-181.0)


def test_station_create_valid_accepts_optional_coordinates():
    station = admin.StationCreate(city_id=1, name="Merkato", latitude=9.03, longitude=38.74)
    assert station.name == "Merkato"
    assert station.latitude == 9.03


def test_route_create_requires_valid_distance_when_provided():
    with pytest.raises(ValidationError):
        admin.RouteCreate(
            origin_station_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            destination_station_id=UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
            distance_km=-5.0,
        )


def test_route_create_distance_must_be_positive_nonzero():
    with pytest.raises(ValidationError):
        admin.RouteCreate(
            origin_station_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            destination_station_id=UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
            distance_km=0.0,
        )


def test_vehicle_create_seat_capacity_must_be_positive():
    with pytest.raises(ValidationError):
        admin.VehicleCreate(
            operator_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            plate_number="AA-001",
            vehicle_type="Bus",
            seat_capacity=0,
        )


def test_vehicle_create_seat_capacity_must_not_exceed_100():
    with pytest.raises(ValidationError):
        admin.VehicleCreate(
            operator_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            plate_number="AA-001",
            vehicle_type="Bus",
            seat_capacity=101,
        )


def test_operator_create_requires_minimum_name_length():
    with pytest.raises(ValidationError):
        admin.OperatorCreate(
            owner_user_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            legal_name="A",
            display_name="Acme",
        )
