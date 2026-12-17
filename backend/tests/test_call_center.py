import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes.call_center import (
    AssistanceRequestCreate,
    AssistanceRequestUpdate,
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
