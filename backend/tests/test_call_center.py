import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes.call_center import (
    AssistanceRequestCreate,
    AssistanceRequestUpdate,
    AssistedBookingCreate,
    validate_request_transition,
    validate_request_assignment,
    validate_assisted_booking_consent,
)


def test_assistance_request_requires_explicit_consent():
    payload = AssistanceRequestCreate(request_note="Please help me book a seat", consent_to_staff_contact=True)
    assert payload.consent_to_staff_contact is True
    with pytest.raises(ValidationError):
        AssistanceRequestCreate(request_note="Please help me book a seat")


def test_assistance_request_note_is_bounded():
    with pytest.raises(ValidationError):
        AssistanceRequestCreate(request_note="x", consent_to_staff_contact=True)
    with pytest.raises(ValidationError):
        AssistanceRequestCreate(request_note="x" * 1001, consent_to_staff_contact=True)


def test_staff_update_accepts_only_known_states():
    assert AssistanceRequestUpdate(status="assigned").status == "assigned"
    with pytest.raises(ValidationError):
        AssistanceRequestUpdate(status="approved")

@pytest.mark.parametrize(
    ("current", "requested"),
    [
        ("requested", "assigned"),
        ("requested", "cancelled"),
        ("assigned", "in_progress"),
        ("assigned", "cancelled"),
        ("in_progress", "completed"),
        ("in_progress", "cancelled"),
    ],
)
def test_assistance_request_allows_only_forward_transitions(current, requested):
    validate_request_transition(current, requested)


@pytest.mark.parametrize(
    ("current", "requested"),
    [
        ("completed", "assigned"),
        ("cancelled", "in_progress"),
        ("requested", "completed"),
        ("in_progress", "assigned"),
        ("assigned", "assigned"),
    ],
)
def test_assistance_request_rejects_invalid_or_duplicate_transitions(current, requested):
    with pytest.raises(HTTPException) as exc:
        validate_request_transition(current, requested)
    assert exc.value.status_code == 409


def test_call_center_staff_endpoints_require_authentication():
    from fastapi.testclient import TestClient
    from app.main import app

    client = TestClient(app)
    assert client.get("/api/v1/call-center/requests").status_code == 401
    assert client.post(
        "/api/v1/call-center/requests",
        json={"request_note": "Please help me book", "consent_to_staff_contact": True},
    ).status_code == 401

def test_assisted_booking_requires_a_valid_seat_id():
    import uuid

    seat_id = uuid.uuid4()
    assert AssistedBookingCreate(seat_id=seat_id).seat_id == seat_id
    with pytest.raises(ValidationError):
        AssistedBookingCreate(seat_id="not-a-uuid")


def test_booking_in_progress_and_booking_created_are_terminal_for_manual_status_edits():
    for state in ("booking_in_progress", "booking_created"):
        with pytest.raises(HTTPException) as exc:
            validate_request_transition(state, "completed")
        assert exc.value.status_code == 409


def test_assisted_booking_endpoints_require_authentication():
    from fastapi.testclient import TestClient
    from app.main import app

    client = TestClient(app)
    request_id = "00000000-0000-0000-0000-000000000001"
    assert client.get(f"/api/v1/call-center/requests/{request_id}/seats").status_code == 401
    assert client.post(
        f"/api/v1/call-center/requests/{request_id}/book",
        headers={"Idempotency-Key": "callcenter-test-123"},
        json={"seat_id": "00000000-0000-0000-0000-000000000002"},
    ).status_code == 401

def test_staff_can_only_update_requests_assigned_to_themselves():
    import uuid

    actor = uuid.uuid4()
    validate_request_assignment(None, actor)
    validate_request_assignment(actor, actor)
    with pytest.raises(HTTPException) as exc:
        validate_request_assignment(uuid.uuid4(), actor)
    assert exc.value.status_code == 403

def test_assisted_booking_requires_a_separate_consent_when_trip_is_selected():
    import uuid

    validate_assisted_booking_consent(None, False)
    validate_assisted_booking_consent(uuid.uuid4(), True)
    with pytest.raises(HTTPException) as exc:
        validate_assisted_booking_consent(uuid.uuid4(), False)
    assert exc.value.status_code == 400
