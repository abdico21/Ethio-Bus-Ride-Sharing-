import pytest
from fastapi import HTTPException
from uuid import UUID

from app.api.v1.routes import bookings


class FakeMappings:
    def __init__(self, row=None):
        self.row = row

    def one_or_none(self):
        return self.row


class FakeResult:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return FakeMappings(self.row)


class FakeSession:
    def __init__(self, row=None):
        self.row = row
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return FakeResult(self.row)

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


TRIP_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
SEAT_ID = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
USER_ID = "cccccccc-cccc-cccc-cccc-cccccccccccc"
KEY = "booking-idempotency-001"


def existing_booking():
    return {
        "id": "dddddddd-dddd-dddd-dddd-dddddddddddd",
        "trip_id": TRIP_ID,
        "seat_id": SEAT_ID,
        "status": "pending",
        "amount_minor": 25000,
        "currency": "ETB",
        "created_at": "2026-12-09T10:00:00+00:00",
    }


@pytest.mark.asyncio
async def test_booking_retry_with_same_key_and_payload_returns_existing_booking():
    row = existing_booking()
    session = FakeSession(row)

    result = await bookings.create_booking(
        bookings.BookingCreate(trip_id=TRIP_ID, seat_id=SEAT_ID),
        {"user_id": USER_ID, "roles": ["passenger"]},
        session,
        KEY,
    )

    assert result == row
    assert len(session.calls) == 1
    assert "passenger_user_id = :user_id and idempotency_key = :key" in session.calls[0][0]
    assert session.calls[0][1] == {"user_id": USER_ID, "key": KEY}
    assert session.commits == 0
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_booking_idempotency_key_cannot_be_reused_for_another_seat():
    row = existing_booking()
    session = FakeSession(row)
    other_seat = UUID("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")

    with pytest.raises(HTTPException) as error:
        await bookings.create_booking(
            bookings.BookingCreate(trip_id=TRIP_ID, seat_id=other_seat),
            {"user_id": USER_ID, "roles": ["passenger"]},
            session,
            KEY,
        )

    assert error.value.status_code == 409
    assert error.value.detail == "Idempotency-Key was already used for a different booking"
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_booking_create_requires_idempotency_key_header_contract():
    from inspect import signature

    parameter = signature(bookings.create_booking).parameters["idempotency_key"]
    assert parameter.default.alias == "Idempotency-Key"
    constraints = parameter.default.metadata
    assert any(getattr(item, "min_length", None) == 8 for item in constraints)
    assert any(getattr(item, "max_length", None) == 128 for item in constraints)
