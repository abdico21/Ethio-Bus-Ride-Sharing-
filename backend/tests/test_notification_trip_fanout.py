"""Tests for notifications.service.dispatch_trip_status_push.

This function fans out per-status push notifications to every confirmed
passenger on a trip. It is entirely untested by the existing suite.
"""
import pytest

from app.notifications import service as notification_service


class _PassengerRow:
    def __init__(self, user_id: str):
        self._user_id = user_id

    def __getitem__(self, idx):
        # The service accesses the first column via row[0].
        assert idx == 0
        return self._user_id


class _QueryResult:
    def __init__(self, passenger_ids: list[str]):
        self._rows = [_PassengerRow(uid) for uid in passenger_ids]

    def all(self):
        return self._rows


class _FanoutSession:
    """Fake session that returns a fixed list of confirmed passengers."""

    def __init__(self, passenger_ids: list[str]):
        self.passenger_ids = passenger_ids
        self.query_params: dict = {}

    async def execute(self, statement, params=None):
        self.query_params = params or {}
        return _QueryResult(self.passenger_ids)


@pytest.fixture
def captured_pushes(monkeypatch) -> list[tuple]:
    calls: list[tuple] = []

    async def _fake_dispatch(session, user_id, title, body, data):
        calls.append((user_id, title, body, data))

    monkeypatch.setattr(notification_service, "dispatch_push", _fake_dispatch)
    return calls


@pytest.mark.asyncio
async def test_boarding_status_sends_correct_title_and_body(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "boarding")
    assert len(captured_pushes) == 1
    _, title, body, _ = captured_pushes[0]
    assert title == "Boarding has started"
    assert "station" in body.lower()


@pytest.mark.asyncio
async def test_in_progress_status_sends_correct_message(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "in_progress")
    _, title, body, _ = captured_pushes[0]
    assert title == "Your bus has departed"
    assert "app" in body.lower()


@pytest.mark.asyncio
async def test_completed_status_sends_correct_message(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "completed")
    _, title, body, _ = captured_pushes[0]
    assert title == "Your trip is complete"
    assert "thank" in body.lower()


@pytest.mark.asyncio
async def test_unknown_status_sends_generic_fallback_message(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "delayed")
    _, title, body, _ = captured_pushes[0]
    assert "update" in title.lower()
    assert "app" in body.lower()


@pytest.mark.asyncio
async def test_push_data_includes_trip_id_and_status(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-xyz", "boarding")
    *_, data = captured_pushes[0]
    assert data["trip_id"] == "trip-xyz"
    assert data["status"] == "boarding"
    assert data["type"] == "trip.status_changed"


@pytest.mark.asyncio
async def test_no_confirmed_passengers_sends_no_pushes(captured_pushes):
    session = _FanoutSession([])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "boarding")
    assert captured_pushes == []


@pytest.mark.asyncio
async def test_multiple_passengers_each_receive_a_push(captured_pushes):
    session = _FanoutSession(["passenger-1", "passenger-2", "passenger-3"])
    await notification_service.dispatch_trip_status_push(session, "trip-aaa", "completed")
    assert len(captured_pushes) == 3
    recipients = {c[0] for c in captured_pushes}
    assert recipients == {"passenger-1", "passenger-2", "passenger-3"}


@pytest.mark.asyncio
async def test_query_scopes_to_confirmed_bookings_for_the_given_trip(captured_pushes):
    session = _FanoutSession(["passenger-1"])
    await notification_service.dispatch_trip_status_push(session, "trip-scoped", "in_progress")
    assert session.query_params.get("trip_id") == "trip-scoped"
