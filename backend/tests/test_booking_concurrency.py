from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest

from app.api.v1.routes import bookings


class Result:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return self

    def one_or_none(self):
        return self.row

    def one(self):
        return self.row


class BookingSession:
    def __init__(self, seat, booking):
        self.seat = seat
        self.booking = booking
        self.calls = []
        self.commits = 0
        self.rollbacks = 0
        self.seat_lock_query = None

    async def execute(self, statement, params):
        sql = str(statement)
        self.calls.append((sql, params))
        if "from public.bookings" in sql and "idempotency_key" in sql:
            return Result()
        if "from public.trip_seats s" in sql:
            self.seat_lock_query = sql
            return Result(self.seat)
        if "update public.bank_transfer_submissions" in sql:
            return Result()
        if "update public.payments" in sql:
            return Result()
        if "update public.bookings" in sql:
            return Result()
        if "insert into public.bookings" in sql:
            return Result(self.booking)
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_booking_creation_locks_trip_row_against_concurrent_cancellation(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(bookings, "create_notification", no_op)
    monkeypatch.setattr(bookings, "dispatch_push", no_op)

    now = datetime.now(timezone.utc)
    trip_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    seat_id = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
    booking_id = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
    seat = {
        "id": seat_id,
        "trip_id": trip_id,
        "active": True,
        "fare_minor": 25000,
        "currency": "ETB",
        "trip_status": "scheduled",
        "departure_at": now + timedelta(hours=3),
    }
    booking = {
        "id": booking_id,
        "trip_id": trip_id,
        "seat_id": seat_id,
        "status": "pending",
        "amount_minor": 25000,
        "currency": "ETB",
        "created_at": now,
    }
    session = BookingSession(seat, booking)

    result = await bookings.create_booking(
        bookings.BookingCreate(trip_id=trip_id, seat_id=seat_id),
        {"user_id": "passenger-test"},
        session,
        "booking-race-2026-001",
    )

    assert result["id"] == booking_id
    assert "join public.bus_trips t" in session.seat_lock_query.lower()
    assert "join public.vehicles v" in session.seat_lock_query.lower()
    assert "join public.routes r" in session.seat_lock_query.lower()
    assert "for update of s, t, v, r" in session.seat_lock_query.lower()
    assert session.commits == 1
    assert session.rollbacks == 0
