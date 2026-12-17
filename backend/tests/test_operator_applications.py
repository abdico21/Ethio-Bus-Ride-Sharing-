from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import operator_applications as route


class Mappings:
    def __init__(self, row=None, rows=None):
        self.row = row
        self.rows = rows or []

    def one_or_none(self):
        return self.row

    def one(self):
        return self.row

    def all(self):
        return self.rows


class Result:
    def __init__(self, row=None, rows=None):
        self.data = Mappings(row, rows)

    def mappings(self):
        return self.data

    def scalar_one(self):
        return self.data.row["id"]


class Session:
    def __init__(self, results):
        self.results = list(results)
        self.calls = []
        self.commits = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        result = self.results.pop(0) if self.results else Result()
        return result

    async def commit(self):
        self.commits += 1


@pytest.mark.asyncio
async def test_submission_uses_authenticated_user_not_client_owner_id():
    session = Session([Result(), Result({
        "id": "app-1", "legal_name": "Wollo Association",
        "display_name": "Wollo", "status": "pending"
    })])
    payload = route.OperatorApplicationCreate(
        legal_name="Wollo Association", display_name="Wollo",
        contact_phone="+251911111111", contact_email="rep@example.com"
    )
    result = await route.submit_application(
        payload, {"user_id": "11111111-1111-1111-1111-111111111111"},
        session
    )
    assert result["status"] == "pending"
    insert_params = session.calls[1][1]
    assert insert_params["user_id"] == "11111111-1111-1111-1111-111111111111"
    assert "owner_user_id" not in insert_params
    assert session.commits == 1


@pytest.mark.asyncio
async def test_duplicate_application_is_rejected_before_insert():
    session = Session([Result({"id": "existing", "status": "pending"})])
    payload = route.OperatorApplicationCreate(
        legal_name="Wollo Association", display_name="Wollo",
        contact_phone="+251911111111", contact_email="rep@example.com"
    )
    with pytest.raises(HTTPException) as error:
        await route.submit_application(payload, {"user_id": "user-1"}, session)
    assert error.value.status_code == 409
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_approval_creates_operator_role_and_audit_atomically():
    app_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    applicant = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
    admin_id = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
    session = Session([
        Result({"id": app_id, "applicant_user_id": applicant, "legal_name": "Wollo Association",
                "display_name": "Wollo", "registration_number": None, "status": "pending"}),
        Result({"id": UUID("dddddddd-dddd-dddd-dddd-dddddddddddd")}),
        Result(),
        Result({"id": app_id, "status": "approved", "review_note": None, "reviewed_at": "now"}),
        Result(),
    ])
    result = await route.review_application(
        app_id, route.ApplicationReview(status="approved"),
        {"user_id": str(admin_id)}, session
    )
    assert result["status"] == "approved"
    assert result["operator_id"] == "dddddddd-dddd-dddd-dddd-dddddddddddd"
    assert "insert into public.user_roles" in session.calls[2][0]
    assert "insert into public.audit_logs" in session.calls[4][0]
    assert session.commits == 1


@pytest.mark.asyncio
async def test_already_reviewed_application_cannot_be_reviewed_twice():
    app_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = Session([Result({"id": app_id, "status": "approved"})])
    with pytest.raises(HTTPException) as error:
        await route.review_application(
            app_id, route.ApplicationReview(status="rejected"),
            {"user_id": "admin-1"}, session
        )
    assert error.value.status_code == 409
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_unverified_email_cannot_submit_or_view_application():
    session = Session([Result({"email": "rep@example.com", "email_confirmed_at": None})])
    with pytest.raises(HTTPException) as error:
        await route.require_verified_active_user(
            {"user_id": "11111111-1111-1111-1111-111111111111"},
            {"email": "rep@example.com"}, session
        )
    assert error.value.status_code == 403


@pytest.mark.asyncio
async def test_confirmed_email_allows_application_dependency():
    session = Session([Result({"email": "rep@example.com", "email_confirmed_at": "2026-12-07T12:00:00Z"})])
    user = {"user_id": "11111111-1111-1111-1111-111111111111", "account_status": "active"}
    result = await route.require_verified_active_user(user, {"email": "rep@example.com"}, session)
    assert result["verified_email"] == "rep@example.com"


@pytest.mark.asyncio
async def test_confirmed_email_must_match_authenticated_token_email():
    session = Session([Result({"email": "rep@example.com", "email_confirmed_at": "2026-12-07T12:00:00Z"})])
    with pytest.raises(HTTPException) as error:
        await route.require_verified_active_user(
            {"user_id": "11111111-1111-1111-1111-111111111111"},
            {"email": "other@example.com"}, session
        )
    assert error.value.status_code == 403


@pytest.mark.asyncio
@pytest.mark.parametrize("status", [None, "pending"])
async def test_admin_list_explicitly_types_optional_status_parameter(status):
    session = Session([Result(rows=[])])
    result = await route.list_applications(status, {"user_id": "admin-1"}, session)
    sql, params = session.calls[0]
    if status is None:
        assert "where a.status = :status" not in sql
        assert params == {}
    else:
        assert "where a.status = :status" in sql
        assert params == {"status": status}
    assert result == {"items": []}

@pytest.mark.asyncio
async def test_concurrent_operator_application_insert_returns_conflict():
    from sqlalchemy.exc import IntegrityError

    class UniqueViolation(Exception):
        sqlstate = "23505"

    class FailingInsertSession(Session):
        def __init__(self):
            super().__init__([Result()])
            self.rollbacks = 0

        async def execute(self, statement, params):
            self.calls.append((str(statement), params))
            if len(self.calls) == 2:
                raise IntegrityError("insert operator application", {}, UniqueViolation())
            return self.results.pop(0)

        async def rollback(self):
            self.rollbacks += 1

    session = FailingInsertSession()
    payload = route.OperatorApplicationCreate(
        legal_name="Wollo Association", display_name="Wollo",
        contact_phone="+251911111111", contact_email="rep@example.com"
    )
    with pytest.raises(HTTPException) as error:
        await route.submit_application(payload, {"user_id": "user-1"}, session)

    assert error.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_confirmed_phone_allows_operator_application_access():
    session = Session([Result({
        "email": None, "email_confirmed_at": None,
        "phone": "+251911111111", "phone_confirmed_at": "2026-12-17T10:00:00Z",
    })])
    user = {"user_id": "11111111-1111-1111-1111-111111111111", "account_status": "active"}
    result = await route.require_verified_active_user(
        user, {"phone": "+251911111111"}, session
    )
    assert result["verified_phone"] == "+251911111111"
    assert result["verified_email"] is None


@pytest.mark.asyncio
async def test_confirmed_phone_must_match_authenticated_token_for_operator():
    session = Session([Result({
        "email": None, "email_confirmed_at": None,
        "phone": "+251911111111", "phone_confirmed_at": "2026-12-17T10:00:00Z",
    })])
    with pytest.raises(HTTPException) as error:
        await route.require_verified_active_user(
            {"user_id": "11111111-1111-1111-1111-111111111111", "account_status": "active"},
            {"phone": "+251922222222"}, session
        )
    assert error.value.status_code == 403
