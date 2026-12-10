from pydantic import ValidationError
import pytest
from fastapi.testclient import TestClient

from app.api.v1.routes.notifications import DeviceRegistration
from app.main import app

client = TestClient(app)


def test_device_registration_accepts_android_token():
    payload = DeviceRegistration(token="fcm-token-" + "x" * 40, platform="android")
    assert payload.platform == "android"


def test_device_registration_rejects_unknown_platform():
    with pytest.raises(ValidationError):
        DeviceRegistration(token="fcm-token-" + "x" * 40, platform="desktop")


def test_notification_read_endpoint_requires_authentication():
    response = client.patch("/api/v1/notifications/00000000-0000-0000-0000-000000000001/read")
    assert response.status_code == 401


def test_device_unregister_requires_authentication():
    response = client.delete("/api/v1/notifications/devices", params={"token": "x" * 30})
    assert response.status_code == 401


def test_booking_message_requires_authentication():
    response = client.get("/api/v1/messages/bookings/00000000-0000-0000-0000-000000000001")
    assert response.status_code == 401


def test_booking_message_send_requires_authentication():
    response = client.post(
        "/api/v1/messages/bookings/00000000-0000-0000-0000-000000000001",
        json={"body": "I am at the station"},
    )
    assert response.status_code == 401


def test_incident_report_requires_authentication():
    response = client.post(
        "/api/v1/incidents",
        json={"trip_id": "00000000-0000-0000-0000-000000000001",
              "category": "medical", "severity": "critical", "description": "Passenger needs help"},
    )
    assert response.status_code == 401


def test_incident_admin_queue_requires_authentication():
    response = client.get("/api/v1/incidents")
    assert response.status_code == 401


def test_internal_reminder_dispatch_requires_job_secret():
    from app.core.db import get_session

    async def unused_session():
        yield None

    app.dependency_overrides[get_session] = unused_session
    try:
        response = client.post("/api/v1/internal/jobs/trip-reminders/dispatch")
        assert response.status_code == 401
    finally:
        app.dependency_overrides.pop(get_session, None)


@pytest.mark.asyncio
async def test_push_device_lookup_failure_is_best_effort(monkeypatch):
    from app.notifications import service as notification_service

    monkeypatch.setattr(
        notification_service.settings,
        "firebase_service_account_json",
        '{"type":"service_account"}',
    )

    class BrokenDeviceLookupSession:
        async def execute(self, statement, params):
            raise RuntimeError("notification_devices lookup unavailable")

    # Push delivery is non-critical: the durable inbox notification has already
    # been committed by the caller, so a lookup outage must not escape.
    await notification_service.dispatch_push(
        BrokenDeviceLookupSession(),
        "00000000-0000-0000-0000-000000000001",
        "Test",
        "Body",
        {"type": "test"},
    )
