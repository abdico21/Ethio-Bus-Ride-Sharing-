"""Tests for tickets.service.issue_ticket_for_confirmed_booking.

The signing helpers (build_signed_qr_payload / verify_signed_qr_payload) are
already tested in test_tickets.py.  This file focuses exclusively on the
database-interaction logic inside issue_ticket_for_confirmed_booking:

- Idempotent re-return when a ticket already exists for the booking
- Rejection when the booking is not in 'confirmed' status
- Happy-path creation when no ticket exists yet
- Conflict-reconciliation when the INSERT returns nothing (concurrent winner)
- RuntimeError when the reconciliation read also returns nothing
"""
from datetime import datetime, timezone

import pytest

from app.tickets.service import issue_ticket_for_confirmed_booking

SECRET = "ticket-service-test-secret-that-is-at-least-32-bytes"

BOOKING_ID = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
EXISTING_TICKET = {
    "id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
    "booking_id": BOOKING_ID,
    "public_ticket_code": "EXISTING-CODE",
    "qr_payload": "{}",
    "issued_at": datetime(2026, 12, 12, tzinfo=timezone.utc),
    "revoked_at": None,
}
NEW_TICKET = {
    "id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
    "booking_id": BOOKING_ID,
    "public_ticket_code": "NEW-CODE",
    "qr_payload": "{}",
    "issued_at": datetime(2026, 12, 12, tzinfo=timezone.utc),
    "revoked_at": None,
}


class _Row(dict):
    """dict-subclass that acts as a SQLAlchemy mapping row."""


class _MappingResult:
    def __init__(self, row):
        self._row = row

    def mappings(self):
        return self

    def first(self):
        return _Row(self._row) if self._row else None


class _IssuanceSession:
    """Configurable fake session for the issuance service."""

    def __init__(self, existing_ticket, booking_status, insert_result, retry_result=None):
        self._existing_ticket = existing_ticket
        self._booking_status = booking_status
        self._insert_result = insert_result
        self._retry_result = retry_result
        self.executed_sqls: list[str] = []

    async def execute(self, statement, params=None):
        sql = str(statement).lower()
        self.executed_sqls.append(sql)
        if "from public.tickets where booking_id" in sql and "for update" in sql and "insert" not in sql:
            if "on conflict" not in sql:
                return _MappingResult(self._existing_ticket)
        if "from public.bookings" in sql and "for update" in sql:
            return _MappingResult({"status": self._booking_status})
        if "insert into public.tickets" in sql:
            return _MappingResult(self._insert_result)
        if "from public.tickets where booking_id" in sql and "for update" not in sql:
            return _MappingResult(self._retry_result)
        return _MappingResult(None)


@pytest.mark.asyncio
async def test_existing_ticket_is_returned_without_creating_a_new_one():
    session = _IssuanceSession(
        existing_ticket=EXISTING_TICKET,
        booking_status="confirmed",
        insert_result=None,
    )
    result = await issue_ticket_for_confirmed_booking(
        session, booking_id=BOOKING_ID, signing_secret=SECRET
    )
    assert result["id"] == EXISTING_TICKET["id"]
    assert result["public_ticket_code"] == EXISTING_TICKET["public_ticket_code"]
    # Must not query the booking or attempt an insert when a ticket already exists.
    assert not any("from public.bookings" in sql for sql in session.executed_sqls)
    assert not any("insert" in sql for sql in session.executed_sqls)


@pytest.mark.asyncio
async def test_unconfirmed_booking_raises_value_error():
    session = _IssuanceSession(
        existing_ticket=None,
        booking_status="pending",
        insert_result=None,
    )
    with pytest.raises(ValueError, match="confirmed"):
        await issue_ticket_for_confirmed_booking(
            session, booking_id=BOOKING_ID, signing_secret=SECRET
        )


@pytest.mark.asyncio
async def test_missing_booking_raises_value_error():
    session = _IssuanceSession(
        existing_ticket=None,
        booking_status=None,  # simulate booking not found
        insert_result=None,
    )

    class _NoneBookingSession(_IssuanceSession):
        async def execute(self, statement, params=None):
            sql = str(statement).lower()
            self.executed_sqls.append(sql)
            if "from public.bookings" in sql:
                return _MappingResult(None)
            return _MappingResult(None)

    s = _NoneBookingSession(None, None, None)
    with pytest.raises(ValueError, match="confirmed"):
        await issue_ticket_for_confirmed_booking(
            s, booking_id=BOOKING_ID, signing_secret=SECRET
        )


@pytest.mark.asyncio
async def test_new_ticket_is_created_for_confirmed_booking():
    session = _IssuanceSession(
        existing_ticket=None,
        booking_status="confirmed",
        insert_result=NEW_TICKET,
    )
    result = await issue_ticket_for_confirmed_booking(
        session, booking_id=BOOKING_ID, signing_secret=SECRET
    )
    assert result["id"] == NEW_TICKET["id"]
    assert result["booking_id"] == BOOKING_ID
    assert any("insert into public.tickets" in sql for sql in session.executed_sqls)


@pytest.mark.asyncio
async def test_conflict_resolution_reads_winning_ticket_when_insert_returns_nothing():
    """When INSERT … ON CONFLICT DO NOTHING returns no row, a concurrent winner
    already committed. The service must re-read and return that existing ticket."""
    session = _IssuanceSession(
        existing_ticket=None,
        booking_status="confirmed",
        insert_result=None,
        retry_result=EXISTING_TICKET,
    )
    result = await issue_ticket_for_confirmed_booking(
        session, booking_id=BOOKING_ID, signing_secret=SECRET
    )
    assert result["id"] == EXISTING_TICKET["id"]


@pytest.mark.asyncio
async def test_conflict_resolution_raises_runtime_error_when_retry_read_fails():
    """If neither the INSERT nor the follow-up read returns a ticket, the service
    must raise RuntimeError rather than silently returning None."""
    session = _IssuanceSession(
        existing_ticket=None,
        booking_status="confirmed",
        insert_result=None,
        retry_result=None,
    )
    with pytest.raises(RuntimeError, match="conflict"):
        await issue_ticket_for_confirmed_booking(
            session, booking_id=BOOKING_ID, signing_secret=SECRET
        )


def test_weak_signing_secret_raises_value_error_before_any_db_access():
    """The service must reject short secrets synchronously, before touching the DB."""
    import asyncio

    class _NeverCalledSession:
        async def execute(self, *a, **kw):
            raise AssertionError("DB must not be accessed with a weak secret")

    with pytest.raises(ValueError, match="secret"):
        asyncio.run(
            issue_ticket_for_confirmed_booking(
                _NeverCalledSession(), booking_id=BOOKING_ID, signing_secret="short"
            )
        )
