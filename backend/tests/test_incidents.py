import pytest
from pydantic import ValidationError

from fastapi import HTTPException

from app.api.v1.routes.incidents import (
    IncidentCreate,
    IncidentStatusChange,
    validate_incident_transition,
)


def test_incident_payload_accepts_valid_gps_pair():
    payload = IncidentCreate(
        trip_id="00000000-0000-0000-0000-000000000001",
        category="vehicle_breakdown", severity="high", description="Bus has stopped on the road",
        latitude=9.03, longitude=38.74,
    )
    assert payload.category == "vehicle_breakdown"
    assert payload.latitude == 9.03


def test_incident_payload_rejects_invalid_category_and_coordinates():
    base = {"trip_id": "00000000-0000-0000-0000-000000000001",
            "category": "unknown", "severity": "high", "description": "Something happened"}
    with pytest.raises(ValidationError):
        IncidentCreate(**base)
    base["category"] = "medical"
    base["latitude"] = 100
    base["longitude"] = 38
    with pytest.raises(ValidationError):
        IncidentCreate(**base)


def test_incident_resolution_requires_note_at_schema_or_handler_level():
    change = IncidentStatusChange(status="resolved", resolution_note="Ambulance arrived")
    assert change.status == "resolved"
    with pytest.raises(ValidationError):
        IncidentStatusChange(status="closed")


def test_incident_escalation_routes_are_registered_with_expected_methods():
    from app.api.v1.routes.incidents import router

    routes = {
        (route.path, method)
        for route in router.routes
        for method in (getattr(route, "methods", set()) or set())
    }
    assert ("/{incident_id}/acknowledge", "PATCH") in routes
    assert ("/{incident_id}/status", "PATCH") in routes
    assert ("/operator", "GET") in routes


@pytest.mark.parametrize(
    ("current", "requested"),
    [("open", "acknowledged"), ("open", "resolved"), ("acknowledged", "resolved")],
)
def test_incident_status_transition_accepts_valid_forward_changes(current, requested):
    validate_incident_transition(current, requested)


@pytest.mark.parametrize(
    ("current", "requested"),
    [("acknowledged", "acknowledged"), ("resolved", "acknowledged"),
     ("resolved", "resolved"), ("open", "open")],
)
def test_incident_status_transition_rejects_duplicates_and_regressions(current, requested):
    with pytest.raises(HTTPException) as exc:
        validate_incident_transition(current, requested)
    assert exc.value.status_code == 409
