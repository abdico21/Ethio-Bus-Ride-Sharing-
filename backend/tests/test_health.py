# CI validation branch: rerun backend tests against current staging integration.
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health():
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_system_info():
    response = client.get("/api/v1/system/info")
    assert response.status_code == 200
    assert response.json()["status"] == "active-development"


def test_me_requires_bearer_token():
    response = client.get("/api/v1/users/me")
    assert response.status_code == 401


def test_transport_routes_requires_bearer_token():
    response = client.get("/api/v1/transport/routes")
    assert response.status_code == 401


def test_create_booking_requires_bearer_token():
    response = client.post(
        "/api/v1/bookings",
        headers={"Idempotency-Key": "booking-test-0001"},
        json={
            "trip_id": "00000000-0000-0000-0000-000000000001",
            "seat_id": "00000000-0000-0000-0000-000000000002",
        },
    )
    assert response.status_code == 401


def test_list_my_bookings_requires_bearer_token():
    response = client.get("/api/v1/bookings/me")
    assert response.status_code == 401


def test_cancel_booking_requires_bearer_token():
    response = client.post("/api/v1/bookings/00000000-0000-0000-0000-000000000001/cancel")
    assert response.status_code == 401


def test_notification_inbox_requires_bearer_token():
    response = client.get("/api/v1/notifications")
    assert response.status_code == 401


def test_device_registration_requires_bearer_token():
    response = client.post(
        "/api/v1/notifications/devices",
        json={"token": "x" * 30, "platform": "android"},
    )
    assert response.status_code == 401
