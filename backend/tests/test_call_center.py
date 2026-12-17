import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes.call_center import (
    AssistanceRequestCreate,
    AssistanceRequestUpdate,
    validate_request_transition,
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
