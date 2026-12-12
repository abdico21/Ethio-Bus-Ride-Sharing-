"""Tests for notifications.service.dispatch_push.

The existing suite never tests dispatch_push directly.  Since Firebase is not
configured in the test environment, the function should return early without
hitting the database or raising.
"""
import pytest

from app.notifications import service as notification_service


class _NeverExecutedSession:
    """DB session that fails if execute is called unexpectedly."""

    async def execute(self, *a, **kw):
        raise AssertionError("dispatch_push must not query the DB when Firebase is not configured")


@pytest.mark.asyncio
async def test_dispatch_push_is_a_no_op_when_firebase_is_not_configured(monkeypatch):
    monkeypatch.setattr(notification_service.settings, "firebase_service_account_json", "")
    session = _NeverExecutedSession()
    # Must return without raising even though session would throw if called.
    await notification_service.dispatch_push(
        session,
        user_id="passenger-aaa",
        title="Test",
        body="Hello",
        data={"type": "test"},
    )


@pytest.mark.asyncio
async def test_dispatch_push_does_not_raise_on_db_failure(monkeypatch):
    """Even if Firebase IS configured, a DB error must be swallowed silently."""
    monkeypatch.setattr(
        notification_service.settings,
        "firebase_service_account_json",
        '{"type": "service_account"}',
    )

    async def _failing_execute(*a, **kw):
        raise RuntimeError("simulated DB failure")

    class _FailingSession:
        async def execute(self, *a, **kw):
            await _failing_execute()

    # Patch _firebase_app to return None so we don't attempt real FCM.
    monkeypatch.setattr(notification_service, "_firebase_app", lambda: None)
    session = _FailingSession()
    # dispatch_push must absorb the DB failure and not propagate it.
    await notification_service.dispatch_push(
        session,
        user_id="passenger-bbb",
        title="Test",
        body="Hello",
        data={"type": "test"},
    )
