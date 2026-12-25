"""Release 53 regression: operator approval confirms a booking and issues its ticket.

This isolated route-level test uses a fake session and stubbed ticket issuer.
It never connects to staging/production databases, banks, payment providers,
or notification services.
"""
import asyncio
from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest
from fastapi import HTTPException

from app.payments.registry import PaymentProviderRegistry
from app.payments.router import BankTransferDecisionBody, create_payment_router

SUBMISSION_ID = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
BOOKING_ID = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
PAYMENT_ID = "cccccccc-cccc-cccc-cccc-cccccccccccc"


class Result:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return self

    def first(self):
        return self.row


class Operator:
    user_id = "operator-owner-test"
    roles = ["operator"]


class ApprovalSession:
    def __init__(self, row):
        self.row = row
        self.statements = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params=None):
        sql = str(statement)
        self.statements.append((sql, params or {}))
        if "select payment_id::text as payment_id, booking_id::text as booking_id" in sql:
            return Result({"payment_id": PAYMENT_ID, "booking_id": BOOKING_ID})
        if "select s.id::text as id, s.payment_id::text as payment_id" in sql:
            return Result(self.row)
        return Result()

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


def _approval_case(monkeypatch, **overrides):
    import app.payments.router as payments_router

    now = datetime.now(timezone.utc)
    row = {
        "id": str(SUBMISSION_ID),
        "payment_id": PAYMENT_ID,
        "booking_id": BOOKING_ID,
        "submission_status": "pending",
        "declared_amount_minor": 25000,
        "currency": "ETB",
        "expires_at": now + timedelta(hours=1),
        "payment_status": "pending",
        "payment_amount": 25000,
        "payment_currency": "ETB",
        "booking_status": "pending",
        "created_at": now,
        "trip_status": "scheduled",
        "departure_at": now + timedelta(hours=4),
        "operator_owner": "operator-owner-test",
    }
    row.update(overrides)
    issued = []

    async def fake_issue_ticket(db, *, booking_id, signing_secret):
        issued.append((db, booking_id, signing_secret))
        return {"id": "ticket-test"}

    monkeypatch.setattr(
        payments_router, "issue_ticket_for_confirmed_booking", fake_issue_ticket
    )
    monkeypatch.setattr(
        payments_router.settings, "ticket_signing_secret", "test-only-signing-secret"
    )
    session = ApprovalSession(row)
    router = create_payment_router(
        get_db_session=lambda: None,
        require_passenger=lambda: Operator(),
        require_operator=lambda: Operator(),
        user_id_getter=lambda principal: principal.user_id,
        providers=PaymentProviderRegistry(),
    )
    endpoint = next(
        route.endpoint for route in router.routes
        if route.path == "/payments/operator/bank-transfers/{submission_id}"
    )
    return row, issued, session, endpoint


def test_operator_approval_confirms_booking_and_issues_ticket(monkeypatch):
    _, issued, session, endpoint = _approval_case(monkeypatch)
    body = BankTransferDecisionBody(
        decision="approved",
        review_note="Matched against isolated test bank statement",
    )

    result = asyncio.run(endpoint(SUBMISSION_ID, body, Operator(), session))

    assert result == {
        "id": str(SUBMISSION_ID),
        "status": "approved",
        "ticket_issued": True,
    }
    assert issued == [(session, BOOKING_ID, "test-only-signing-secret")]
    sql = [statement.lower() for statement, _ in session.statements]
    assert any("update public.payments set status = 'succeeded'" in item for item in sql)
    assert any("update public.bookings set status = 'confirmed'" in item for item in sql)
    assert any("update public.bank_transfer_submissions" in item for item in sql)
    assert any("insert into public.audit_logs" in item for item in sql)
    audit_sql = next(item for item in sql if "insert into public.audit_logs" in item)
    assert "cast(:decision as text)" in audit_sql
    assert "cast(:note as text)" in audit_sql
    assert session.commits == 1
    assert session.rollbacks == 0


def test_operator_rejection_fails_payment_without_confirming_booking_or_issuing_ticket(monkeypatch):
    _, issued, session, endpoint = _approval_case(monkeypatch)
    body = BankTransferDecisionBody(
        decision="rejected",
        review_note="Transfer reference was not found in statement",
    )

    result = asyncio.run(endpoint(SUBMISSION_ID, body, Operator(), session))

    assert result == {
        "id": str(SUBMISSION_ID),
        "status": "rejected",
        "ticket_issued": False,
    }
    sql = [statement.lower() for statement, _ in session.statements]
    assert any("update public.payments set status = 'failed'" in item for item in sql)
    assert not any("update public.payments set status = 'succeeded'" in item for item in sql)
    assert not any("update public.bookings set status = 'confirmed'" in item for item in sql)
    assert not any("insert into public.tickets" in item for item in sql)
    assert issued == []
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.parametrize(
    ("overrides", "expected_status"),
    [
        ({"operator_owner": "different-operator"}, 404),
        ({"declared_amount_minor": 25001}, 409),
        ({"currency": "USD"}, 409),
        ({"expires_at": datetime.now(timezone.utc) - timedelta(seconds=1)}, 409),
        ({"booking_status": "confirmed"}, 409),
        ({"trip_status": "cancelled"}, 409),
        ({"departure_at": datetime.now(timezone.utc) - timedelta(minutes=1)}, 409),
        ({"submission_status": "approved"}, 409),
        ({"payment_status": "succeeded"}, 409),
    ],
)
def test_operator_approval_rejects_unsafe_or_unauthorized_review(
    monkeypatch, overrides, expected_status
):
    _, issued, session, endpoint = _approval_case(monkeypatch, **overrides)
    body = BankTransferDecisionBody(
        decision="approved",
        review_note="Attempted approval against an invalid review fixture",
    )

    with pytest.raises(HTTPException) as error:
        asyncio.run(endpoint(SUBMISSION_ID, body, Operator(), session))

    assert error.value.status_code == expected_status
    assert issued == []
    assert session.commits == 0
    assert session.rollbacks == 1
