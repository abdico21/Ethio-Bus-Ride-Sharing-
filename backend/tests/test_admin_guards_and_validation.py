"""Tests for admin route guards and model validation not covered elsewhere.

Covers:
- RefundReviewAction Pydantic model validation
- change_vehicle_status guard (active trips block un-verification)
- set_route_active guard (active trips block deactivation)
- review_refund_reconciliation early-exit checks (complete without reference,
  approve/reject on non-requested status, complete on non-approved status)
"""
from uuid import UUID

import pytest
from fastapi import HTTPException
from pydantic import ValidationError

from app.api.v1.routes import admin


# ---------------------------------------------------------------------------
# RefundReviewAction model validation
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("action", ["approve", "reject", "complete"])
def test_refund_review_action_accepts_all_supported_actions(action):
    obj = admin.RefundReviewAction(action=action)
    assert obj.action == action


def test_refund_review_action_rejects_unsupported_action():
    with pytest.raises(ValidationError):
        admin.RefundReviewAction(action="cancel")


def test_refund_review_action_rejects_empty_action():
    with pytest.raises(ValidationError):
        admin.RefundReviewAction(action="")


def test_refund_review_action_refund_reference_too_short_raises():
    with pytest.raises(ValidationError):
        admin.RefundReviewAction(action="complete", refund_reference="short")


def test_refund_review_action_refund_reference_too_long_raises():
    with pytest.raises(ValidationError):
        admin.RefundReviewAction(action="complete", refund_reference="x" * 129)


def test_refund_review_action_normalize_strips_whitespace_from_reference():
    obj = admin.RefundReviewAction(action="complete", refund_reference="  REF-20261212  ")
    assert obj.refund_reference == "REF-20261212"


def test_refund_review_action_admin_note_accepts_none():
    obj = admin.RefundReviewAction(action="approve")
    assert obj.admin_note is None


def test_refund_review_action_admin_note_too_long_raises():
    with pytest.raises(ValidationError):
        admin.RefundReviewAction(action="approve", admin_note="x" * 1001)


# ---------------------------------------------------------------------------
# Shared session helpers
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


class _SequencedSession:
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


ADMIN_USER = {"user_id": "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"}
VEHICLE_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
ROUTE_ID = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
REQUEST_ID = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")


# ---------------------------------------------------------------------------
# change_vehicle_status – active trips guard
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_vehicle_status_change_to_inactive_blocked_by_active_trips():
    # Vehicle is currently 'verified'; changing to 'inactive' (not 'verified')
    # triggers the guard. Session returns vehicle row then active trip count > 0.
    session = _SequencedSession([
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "verified"},
        1,  # one active trip
    ])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_vehicle_status(
            VEHICLE_ID,
            admin.StatusChange(status="inactive", reason="End of season"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0
    active_trip_query = session.calls[1][0]
    assert "public.bus_trips" in active_trip_query
    assert "scheduled" in active_trip_query


@pytest.mark.asyncio
async def test_vehicle_status_change_to_rejected_blocked_by_active_trips():
    session = _SequencedSession([
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "verified"},
        2,  # two active trips
    ])
    with pytest.raises(HTTPException) as exc_info:
        await admin.change_vehicle_status(
            VEHICLE_ID,
            admin.StatusChange(status="rejected"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_vehicle_status_change_to_inactive_succeeds_when_no_active_trips():
    session = _SequencedSession([
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "verified"},
        0,  # no active trips
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "inactive"},
        None,  # audit log insert
    ])
    result = await admin.change_vehicle_status(
        VEHICLE_ID,
        admin.StatusChange(status="inactive"),
        ADMIN_USER,
        session,
    )
    assert result["status"] == "inactive"
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_vehicle_status_change_to_verified_skips_active_trips_guard():
    # Verifying a pending vehicle never needs to check active trips.
    session = _SequencedSession([
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "pending"},
        {"id": str(VEHICLE_ID), "plate_number": "AA-00001", "status": "verified"},
        None,  # audit log
    ])
    result = await admin.change_vehicle_status(
        VEHICLE_ID,
        admin.StatusChange(status="verified"),
        ADMIN_USER,
        session,
    )
    assert result["status"] == "verified"
    assert not any("count(*)" in sql for sql, _ in session.calls)
    assert session.commits == 1


# ---------------------------------------------------------------------------
# set_route_active – deactivation guard
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_route_deactivation_blocked_by_active_trips():
    session = _SequencedSession([
        {"id": str(ROUTE_ID), "active": True},
        3,  # three active trips
    ])
    with pytest.raises(HTTPException) as exc_info:
        await admin.set_route_active(ROUTE_ID, False, ADMIN_USER, session)
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1
    guard_sql = session.calls[1][0]
    assert "public.bus_trips" in guard_sql
    assert "route_id" in guard_sql


@pytest.mark.asyncio
async def test_route_deactivation_succeeds_when_no_active_trips():
    session = _SequencedSession([
        {"id": str(ROUTE_ID), "active": True},
        0,  # no active trips
        {"id": str(ROUTE_ID), "active": False},
        None,  # audit log
    ])
    result = await admin.set_route_active(ROUTE_ID, False, ADMIN_USER, session)
    assert result["active"] is False
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_route_activation_does_not_check_for_active_trips():
    # Activating a route is always safe – no guard should run.
    session = _SequencedSession([
        {"id": str(ROUTE_ID), "active": False},
        {"id": str(ROUTE_ID), "active": True},
        None,  # audit log
    ])
    result = await admin.set_route_active(ROUTE_ID, True, ADMIN_USER, session)
    assert result["active"] is True
    # Only two SQL statements: the FOR UPDATE read and the UPDATE – no COUNT query.
    sql_statements = [sql for sql, _ in session.calls if sql not in ("COMMIT", "ROLLBACK")]
    assert not any("count(*)" in sql for sql in sql_statements)


# ---------------------------------------------------------------------------
# review_refund_reconciliation – early-exit validation
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_complete_refund_without_reference_raises_before_database_access():
    session = _SequencedSession([])
    with pytest.raises(HTTPException) as exc_info:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="complete"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 422
    assert session.calls == []


class _RefundSession:
    """Returns configurable rows for the refund review workflow."""

    def __init__(self, rows: list):
        self._rows = list(rows)
        self.calls: list[tuple] = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        self.calls.append((str(statement).lower(), params or {}))
        row = self._rows.pop(0) if self._rows else None
        if isinstance(row, bool):
            return _Result(scalar=row)
        if isinstance(row, int):
            return _Result(scalar=row)
        return _Result(row=row)

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_approve_action_on_non_requested_status_raises_409():
    session = _RefundSession([{
        "request_id": str(REQUEST_ID),
        "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        "payment_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "passenger_user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
        "request_status": "approved",  # already approved – cannot approve again
        "refund_amount_minor": 25000,
        "currency": "ETB",
    }])
    with pytest.raises(HTTPException) as exc_info:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="approve"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_reject_action_on_non_requested_status_raises_409():
    session = _RefundSession([{
        "request_id": str(REQUEST_ID),
        "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
        "payment_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "passenger_user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
        "request_status": "rejected",  # already rejected
        "refund_amount_minor": 25000,
        "currency": "ETB",
    }])
    with pytest.raises(HTTPException) as exc_info:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="reject"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_complete_action_on_non_approved_status_raises_409():
    session = _RefundSession([
        {
            "request_id": str(REQUEST_ID),
            "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
            "payment_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
            "passenger_user_id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
            "request_status": "requested",  # not yet approved
            "refund_amount_minor": 25000,
            "currency": "ETB",
        },
    ])
    with pytest.raises(HTTPException) as exc_info:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="complete", refund_reference="REF-20261212-001"),
            ADMIN_USER,
            session,
        )
    assert exc_info.value.status_code == 409
    assert session.rollbacks == 1
