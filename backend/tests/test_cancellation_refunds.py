from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import admin, bookings


BOOKING_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
PAYMENT_ID = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
REQUEST_ID = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
PASSENGER_ID = "dddddddd-dddd-dddd-dddd-dddddddddddd"
ADMIN_ID = "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"


class Result:
    def __init__(self, row=None, scalar=None):
        self.row = row
        self.scalar_value = scalar

    def mappings(self):
        return self

    def first(self):
        return self.row

    def one(self):
        return self.row

    def scalar(self):
        return self.scalar_value


class PassengerCancellationSession:
    def __init__(self, trip_status="scheduled", booking_owner=PASSENGER_ID, payment_amount=25000, existing_request=False):
        self.trip_status = trip_status
        self.booking_owner = booking_owner
        self.payment_amount = payment_amount
        self.existing_request = existing_request
        self.payment_locked = False
        self.commits = 0
        self.rollbacks = 0
        self.inserted = False
        self.calls = []

    async def execute(self, statement, params=None):
        sql = str(statement).lower()
        params = params or {}
        self.calls.append((sql, params))
        if "from public.bookings" in sql:
            if "b.passenger_user_id = :user_id" in sql and params.get("user_id") != self.booking_owner:
                return Result()
            return Result({
                "id": str(BOOKING_ID),
                "passenger_user_id": self.booking_owner,
                "status": "confirmed",
                "amount_minor": 25000,
                "currency": "ETB",
                "trip_status": self.trip_status,
                "departure_at": datetime.now(timezone.utc) + timedelta(hours=4),
            })
        if "from public.booking_cancellation_requests" in sql and "select" in sql:
            if self.existing_request:
                return Result({
                    "id": str(REQUEST_ID),
                    "status": "approved",
                    "refund_amount_minor": 25000,
                    "currency": "ETB",
                    "requested_at": datetime.now(timezone.utc),
                    "reviewed_at": datetime.now(timezone.utc),
                    "completed_at": None,
                })
            return Result()
        if "from public.payments" in sql:
            self.payment_locked = True
            return Result({"id": PAYMENT_ID, "amount_minor": self.payment_amount, "currency": "ETB"})
        if "insert into public.booking_cancellation_requests" in sql:
            self.inserted = True
            return Result({
                "id": str(REQUEST_ID),
                "status": "requested",
                "refund_amount_minor": 25000,
                "currency": "ETB",
                "requested_at": datetime.now(timezone.utc),
            })
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


class PendingBookingCancellationSession:
    def __init__(self, booking_owner=PASSENGER_ID):
        self.booking_owner = booking_owner
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        sql = str(statement).lower()
        params = params or {}
        self.calls.append((sql, params))
        if "from public.bookings b" in sql and "for update" in sql:
            if params.get("user_id") != self.booking_owner:
                return Result()
            return Result({
                "id": str(BOOKING_ID),
                "passenger_user_id": self.booking_owner,
                "status": "pending",
            })
        if "select exists" in sql and "from public.payments" in sql:
            return Result(scalar=False)
        if "update public.bookings" in sql:
            return Result()
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_pending_booking_cancellation_locks_only_the_authenticated_passengers_booking(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(bookings, "create_notification", no_op)
    monkeypatch.setattr(bookings, "dispatch_push", no_op)
    session = PendingBookingCancellationSession()

    result = await bookings.cancel_my_booking(
        BOOKING_ID, {"user_id": PASSENGER_ID}, session
    )

    lock_sql, lock_params = session.calls[0]
    assert "b.passenger_user_id = :user_id" in lock_sql
    assert lock_params == {"booking_id": str(BOOKING_ID), "user_id": PASSENGER_ID}
    assert result == {"id": str(BOOKING_ID), "status": "cancelled"}
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_passenger_cannot_cancel_another_passengers_pending_booking(monkeypatch):
    session = PendingBookingCancellationSession(
        booking_owner="ffffffff-ffff-ffff-ffff-ffffffffffff"
    )

    with pytest.raises(HTTPException) as error:
        await bookings.cancel_my_booking(
            BOOKING_ID, {"user_id": PASSENGER_ID}, session
        )

    assert error.value.status_code == 404
    assert len(session.calls) == 1
    assert not any("update public.bookings" in sql for sql, _ in session.calls)
    assert session.rollbacks == 1
    assert session.commits == 0


class AdminRefundSession:
    def __init__(self, request_status="approved", payment_status="succeeded", booking_status="confirmed", ticket_scanned=False):
        self.request_status = request_status
        self.payment_status = payment_status
        self.booking_status = booking_status
        self.ticket_scanned = ticket_scanned
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        sql = str(statement).lower()
        self.calls.append((sql, params or {}))
        if "from public.booking_cancellation_requests r" in sql and "for update of r" in sql:
            return Result({
                "request_id": str(REQUEST_ID),
                "booking_id": str(BOOKING_ID),
                "payment_id": PAYMENT_ID,
                "passenger_user_id": PASSENGER_ID,
                "request_status": self.request_status,
                "refund_amount_minor": 25000,
                "currency": "ETB",
            })
        if "select id from public.tickets" in sql:
            return Result()
        if "select status::text as status" in sql and "from public.bookings" in sql:
            return Result({"status": self.booking_status})
        if "from public.payments" in sql and "for update" in sql:
            return Result({"status": self.payment_status})
        if "select exists" in sql and "ticket_scans" in sql:
            return Result(scalar=self.ticket_scanned)
        if "update public.payments" in sql:
            return Result({"id": PAYMENT_ID})
        if "update public.bookings" in sql:
            return Result({"id": str(BOOKING_ID)})
        if "update public.tickets" in sql:
            return Result()
        if "update public.booking_cancellation_requests" in sql:
            return Result()
        if "insert into public.audit_logs" in sql:
            return Result()
        raise AssertionError(f"Unexpected SQL: {sql}")

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_passenger_can_request_review_for_confirmed_paid_booking(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(bookings, "create_notification", no_op)
    monkeypatch.setattr(bookings, "dispatch_push", no_op)
    session = PassengerCancellationSession()

    result = await bookings.request_paid_booking_cancellation(
        BOOKING_ID,
        bookings.CancellationRequestCreate(reason="Unexpected travel change"),
        {"user_id": PASSENGER_ID},
        session,
    )

    assert result["id"] == str(REQUEST_ID)
    assert result["status"] == "requested"
    assert result["refund_amount_minor"] == 25000
    assert session.inserted is True
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_refund_completion_requires_reference():
    session = AdminRefundSession()
    with pytest.raises(HTTPException) as error:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="complete"),
            {"user_id": ADMIN_ID},
            session,
        )
    assert error.value.status_code == 422
    assert session.commits == 0


@pytest.mark.asyncio
async def test_admin_cannot_complete_refund_before_approval(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(admin, "create_notification", no_op)
    monkeypatch.setattr(admin, "dispatch_push", no_op)
    session = AdminRefundSession(request_status="requested")

    with pytest.raises(HTTPException) as error:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="complete", refund_reference="BANK-REF-20261210"),
            {"user_id": ADMIN_ID},
            session,
        )

    assert error.value.status_code == 409
    assert not any("update public.payments" in sql for sql, _ in session.calls)
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_admin_completes_refund_and_closes_booking(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(admin, "create_notification", no_op)
    monkeypatch.setattr(admin, "dispatch_push", no_op)
    session = AdminRefundSession()

    result = await admin.review_refund_reconciliation(
        REQUEST_ID,
        admin.RefundReviewAction(action="complete", refund_reference="BANK-REF-20261210"),
        {"user_id": ADMIN_ID},
        session,
    )

    assert result["status"] == "completed"
    assert result["refund_reference"] == "BANK-REF-20261210"
    assert any("update public.payments" in sql for sql, _ in session.calls)
    assert any("update public.bookings" in sql for sql, _ in session.calls)
    assert any("update public.tickets" in sql and "revoked_at" in sql for sql, _ in session.calls)
    ticket_lock_index = next(i for i, (sql, _) in enumerate(session.calls) if "select id from public.tickets" in sql)
    booking_lock_index = next(i for i, (sql, _) in enumerate(session.calls) if "select status::text as status" in sql and "from public.bookings" in sql)
    payment_lock_index = next(i for i, (sql, _) in enumerate(session.calls) if "from public.payments" in sql and "for update" in sql)
    assert ticket_lock_index < booking_lock_index < payment_lock_index
    assert any("status = 'completed'" in sql for sql, _ in session.calls)
    assert session.commits == 1
    assert session.rollbacks == 0


def test_cancellation_and_refund_review_routes_are_mounted():
    from app.api.v1.router import api_router

    routes = {(route.path, tuple(sorted(route.methods or []))) for route in api_router.routes}
    assert ("/bookings/{booking_id}/cancellation-requests", ("POST",)) in routes
    assert ("/admin/refund-reconciliation", ("GET",)) in routes
    assert ("/admin/refund-reconciliation/{request_id}", ("PATCH",)) in routes


@pytest.mark.asyncio
async def test_passenger_cannot_request_cancellation_after_trip_departure():
    session = PassengerCancellationSession(trip_status="in_progress")

    with pytest.raises(HTTPException) as error:
        await bookings.request_paid_booking_cancellation(
            BOOKING_ID,
            bookings.CancellationRequestCreate(reason="Unexpected travel change"),
            {"user_id": PASSENGER_ID},
            session,
        )

    assert error.value.status_code == 409
    assert session.inserted is False
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_passenger_cannot_request_refund_for_mismatched_payment_amount():
    session = PassengerCancellationSession(payment_amount=20000)

    with pytest.raises(HTTPException) as error:
        await bookings.request_paid_booking_cancellation(
            BOOKING_ID,
            bookings.CancellationRequestCreate(reason="Unexpected travel change"),
            {"user_id": PASSENGER_ID},
            session,
        )

    assert error.value.status_code == 409
    assert session.inserted is False
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_passenger_cannot_request_cancellation_for_another_users_booking():
    session = PassengerCancellationSession(booking_owner="ffffffff-ffff-ffff-ffff-ffffffffffff")

    with pytest.raises(HTTPException) as error:
        await bookings.request_paid_booking_cancellation(
            BOOKING_ID,
            bookings.CancellationRequestCreate(reason="Unexpected travel change"),
            {"user_id": PASSENGER_ID},
            session,
        )

    assert error.value.status_code == 404
    booking_sql, booking_params = session.calls[0]
    assert "b.passenger_user_id = :user_id" in booking_sql
    assert booking_params == {"booking_id": str(BOOKING_ID), "user_id": PASSENGER_ID}
    assert session.inserted is False
    assert session.rollbacks == 1


@pytest.mark.asyncio
async def test_admin_cannot_complete_refund_after_ticket_was_scanned(monkeypatch):
    async def no_op(*args, **kwargs):
        return None

    monkeypatch.setattr(admin, "create_notification", no_op)
    monkeypatch.setattr(admin, "dispatch_push", no_op)
    session = AdminRefundSession(ticket_scanned=True)

    with pytest.raises(HTTPException) as error:
        await admin.review_refund_reconciliation(
            REQUEST_ID,
            admin.RefundReviewAction(action="complete", refund_reference="BANK-REF-20261210"),
            {"user_id": ADMIN_ID},
            session,
        )

    assert error.value.status_code == 409
    assert not any("update public.payments" in sql for sql, _ in session.calls)
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_cancellation_retry_returns_existing_request_before_payment_lock():
    session = PassengerCancellationSession(trip_status="in_progress", existing_request=True)

    result = await bookings.request_paid_booking_cancellation(
        BOOKING_ID,
        bookings.CancellationRequestCreate(reason="Retry cancellation request"),
        {"user_id": PASSENGER_ID},
        session,
    )

    assert result["already_exists"] is True
    assert result["status"] == "approved"
    assert session.payment_locked is False
    assert session.commits == 1
    assert session.rollbacks == 0


def test_refund_reference_is_trimmed_before_storage():
    action = admin.RefundReviewAction(
        action="complete",
        refund_reference="  BANK-REF-20261210  ",
    )
    assert action.refund_reference == "BANK-REF-20261210"


def test_refund_reference_rejects_whitespace_only():
    from pydantic import ValidationError

    with pytest.raises(ValidationError):
        admin.RefundReviewAction(
            action="complete",
            refund_reference="        ",
        )
