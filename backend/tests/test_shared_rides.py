from datetime import datetime, timedelta, timezone
import json
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app.api.v1.routes.shared_rides import (
    RideRequestCreate,
    SharedRideCreate,
    SharedRideUpdate,
    _write_shared_ride_audit,
    search_shared_rides,
)
from app.api.v1.routes.transport import list_cities
from app.main import app

client = TestClient(app)


def test_shared_ride_requires_timezone_aware_future_departure():
    with pytest.raises(ValidationError):
        SharedRideCreate(
            vehicle_id="00000000-0000-0000-0000-000000000001",
            origin_label="Bishoftu",
            destination_label="Addis Ababa",
            origin_latitude=8.75,
            origin_longitude=38.98,
            destination_latitude=9.03,
            destination_longitude=38.74,
            departure_at=(datetime.now(timezone.utc) + timedelta(days=1)).replace(tzinfo=None),
            available_seats=3,
            fare_per_seat_minor=50000,
        )


def test_shared_ride_accepts_place_names_without_coordinates():
    ride = SharedRideCreate(vehicle_id="00000000-0000-0000-0000-000000000001", origin_label="Shakiso Bus Station", destination_label="Adola", departure_at=datetime.now(timezone.utc) + timedelta(days=1), available_seats=3, fare_per_seat_minor=50000)
    assert ride.origin_latitude is None and ride.destination_latitude is None


def test_shared_ride_rejects_partial_coordinates():
    with pytest.raises(ValidationError):
        SharedRideCreate(vehicle_id="00000000-0000-0000-0000-000000000001", origin_label="Bishoftu", destination_label="Addis Ababa", origin_latitude=8.75, departure_at=datetime.now(timezone.utc) + timedelta(days=1), available_seats=3, fare_per_seat_minor=50000)


def test_shared_ride_rejects_out_of_range_coordinates():
    with pytest.raises(ValidationError):
        SharedRideCreate(
            vehicle_id="00000000-0000-0000-0000-000000000001",
            origin_label="Bishoftu",
            destination_label="Addis Ababa",
            origin_latitude=190,
            origin_longitude=38.98,
            destination_latitude=9.03,
            destination_longitude=38.74,
            departure_at=datetime.now(timezone.utc) + timedelta(days=1),
            available_seats=3,
            fare_per_seat_minor=50000,
        )


def test_ride_request_seat_count_is_bounded():
    with pytest.raises(ValidationError):
        RideRequestCreate(seats_requested=9, pickup_label="Bishoftu", dropoff_label="Addis Ababa")


@pytest.mark.parametrize(
    ("method", "path", "json_body"),
    [
        ("post", "/api/v1/shared-rides", {
            "vehicle_id": "00000000-0000-0000-0000-000000000001",
            "origin_label": "Bishoftu", "destination_label": "Addis Ababa",
            "origin_latitude": 8.75, "origin_longitude": 38.98,
            "destination_latitude": 9.03, "destination_longitude": 38.74,
            "departure_at": "2030-01-01T08:00:00+03:00",
            "available_seats": 3, "fare_per_seat_minor": 50000,
        }),
        ("get", "/api/v1/shared-rides/search?origin_latitude=8.75&origin_longitude=38.98&destination_latitude=9.03&destination_longitude=38.74&departure_from=2030-01-01T00:00:00%2B03:00&departure_to=2030-01-02T00:00:00%2B03:00", None),
        ("get", "/api/v1/shared-rides/me", None),
        ("get", "/api/v1/shared-rides/vehicles/me", None),
        ("post", "/api/v1/shared-rides/00000000-0000-0000-0000-000000000001/requests", {
            "seats_requested": 1, "pickup_label": "Bishoftu", "dropoff_label": "Addis Ababa",
        }),
        ("get", "/api/v1/shared-rides/00000000-0000-0000-0000-000000000001/requests", None),
        ("patch", "/api/v1/shared-rides/requests/00000000-0000-0000-0000-000000000001", {"decision": "accepted"}),
        ("delete", "/api/v1/shared-rides/requests/00000000-0000-0000-0000-000000000001", None),
        ("get", "/api/v1/shared-rides/requests/me", None),
        ("patch", "/api/v1/shared-rides/00000000-0000-0000-0000-000000000001", {"origin_label": "Bishoftu"}),
        ("post", "/api/v1/shared-rides/00000000-0000-0000-0000-000000000001/cancel", None),
    ],
)
def test_shared_ride_endpoints_require_authentication(method, path, json_body):
    response = client.request(method.upper(), path, json=json_body)
    assert response.status_code == 401


def test_shared_ride_update_requires_at_least_one_field():
    with pytest.raises(ValidationError):
        SharedRideUpdate()


def test_shared_ride_update_rejects_naive_departure():
    with pytest.raises(ValidationError):
        SharedRideUpdate(departure_at=(datetime.now(timezone.utc) + timedelta(days=1)).replace(tzinfo=None))


def test_shared_ride_update_rejects_partial_coordinate_changes():
    with pytest.raises(ValidationError, match="provide all four coordinates"):
        SharedRideUpdate(origin_latitude=8.75)


def test_shared_ride_update_accepts_complete_coordinate_changes():
    update = SharedRideUpdate(
        origin_latitude=8.75,
        origin_longitude=38.98,
        destination_latitude=9.03,
        destination_longitude=38.74,
    )
    assert update.origin_latitude == 8.75
    assert update.destination_longitude == 38.74


def test_shared_ride_update_allows_non_coordinate_changes():
    update = SharedRideUpdate(origin_label="Shakiso Bus Station")
    assert update.origin_label == "Shakiso Bus Station"


@pytest.mark.asyncio
async def test_shared_ride_audit_event_is_written_with_json_metadata():
    session = SimpleNamespace(execute=AsyncMock())
    metadata = {"ride_id": "ride-123", "seats_requested": 2}

    await _write_shared_ride_audit(
        session,
        actor_user_id="actor-123",
        action="ride_request.created",
        resource_type="ride_request",
        resource_id="request-123",
        metadata=metadata,
    )

    session.execute.assert_awaited_once()
    statement, parameters = session.execute.await_args.args
    assert "insert into public.audit_logs" in str(statement).lower()
    assert parameters["actor_user_id"] == "actor-123"
    assert parameters["action"] == "ride_request.created"
    assert parameters["resource_type"] == "ride_request"
    assert parameters["resource_id"] == "request-123"
    assert json.loads(parameters["metadata"]) == metadata


@pytest.mark.asyncio
async def test_shared_ride_search_matches_driver_offers_by_city_labels():
    rows = SimpleNamespace(all=lambda: [])
    session = SimpleNamespace(execute=AsyncMock(return_value=SimpleNamespace(mappings=lambda: rows)))
    start = datetime.now(timezone.utc) + timedelta(hours=1)
    result = await search_shared_rides(
        _={},
        session=session,
        origin_latitude=None,
        origin_longitude=None,
        destination_latitude=None,
        destination_longitude=None,
        origin_label="Bishoftu",
        destination_label="Addis Ababa",
        departure_from=start,
        departure_to=start + timedelta(hours=12),
        radius_km=10,
        seats=1,
        limit=30,
        offset=0,
    )
    assert result["items"] == []
    statement, parameters = session.execute.await_args.args
    assert "lower(trim(r.origin_label)) = lower(trim(:origin_label))" in str(statement)
    assert parameters["origin_label"] == "Bishoftu"
    assert parameters["destination_label"] == "Addis Ababa"
    assert parameters["has_labels"] is True
    assert parameters["has_coordinates"] is False


@pytest.mark.asyncio
async def test_shared_ride_search_rejects_partial_gps_coordinates():
    session = SimpleNamespace(execute=AsyncMock())
    start = datetime.now(timezone.utc) + timedelta(hours=1)
    with pytest.raises(HTTPException) as error:
        await search_shared_rides(
            _={},
            session=session,
            origin_latitude=8.75,
            origin_longitude=None,
            destination_latitude=None,
            destination_longitude=None,
            origin_label=None,
            destination_label=None,
            departure_from=start,
            departure_to=start + timedelta(hours=12),
            radius_km=10,
            seats=1,
            limit=30,
            offset=0,
        )
    assert error.value.status_code == 422
    session.execute.assert_not_awaited()


@pytest.mark.asyncio
async def test_transport_city_list_returns_directory_not_only_routed_cities():
    rows = [
        {"id": 1, "name": "Bishoftu", "region": "Oromia", "location_type": "unspecified"},
        {"id": 2, "name": "Dessie", "region": "Amhara", "location_type": "unspecified"},
    ]
    mappings = SimpleNamespace(all=lambda: rows)
    session = SimpleNamespace(execute=AsyncMock(return_value=SimpleNamespace(mappings=lambda: mappings)))
    result = await list_cities(_={}, session=session)
    assert result["items"] == rows
    statement = str(session.execute.await_args.args[0]).lower()
    assert "from public.cities" in statement
    assert "country_code = 'et'" in statement
    assert "join public.stations" not in statement
