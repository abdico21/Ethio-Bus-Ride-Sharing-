from datetime import date, timedelta
from uuid import UUID

import pytest
from fastapi import HTTPException

from app.api.v1.routes import driver_applications as route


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


class Session:
    def __init__(self, results):
        self.results = list(results)
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return self.results.pop(0) if self.results else Result()

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


def valid_payload():
    return route.DriverApplicationCreate(
        license_number="ET-DL-123456",
        license_class="B",
        license_expiry_date=date.today() + timedelta(days=365),
        experience_years=5,
        contact_phone="+251911111111",
    )


@pytest.mark.asyncio
async def test_submission_uses_authenticated_user_and_never_accepts_client_role():
    session = Session([Result(), Result({
        "id": "app-1", "license_number": "ET-DL-123456", "status": "pending"
    })])
    result = await route.submit_driver_application(
        valid_payload(), {"user_id": "11111111-1111-1111-1111-111111111111"}, session
    )
    assert result["status"] == "pending"
    params = session.calls[1][1]
    assert params["user_id"] == "11111111-1111-1111-1111-111111111111"
    assert "role" not in params and "user_id" not in valid_payload().model_dump()
    assert session.commits == 1


@pytest.mark.asyncio
async def test_expired_license_cannot_be_submitted():
    session = Session([])
    payload = route.DriverApplicationCreate(
        license_number="ET-DL-123456", license_class="B",
        license_expiry_date=date.today(), experience_years=5,
        contact_phone="+251911111111",
    )
    with pytest.raises(HTTPException) as error:
        await route.submit_driver_application(payload, {"user_id": "user-1"}, session)
    assert error.value.status_code == 422
    assert session.calls == []


@pytest.mark.asyncio
async def test_duplicate_driver_application_is_rejected():
    session = Session([Result({"id": "existing", "status": "pending"})])
    with pytest.raises(HTTPException) as error:
        await route.submit_driver_application(valid_payload(), {"user_id": "user-1"}, session)
    assert error.value.status_code == 409
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_admin_approval_assigns_driver_role_and_audits_atomically():
    app_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    applicant = UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
    admin_id = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
    session = Session([
        Result({"id": app_id, "applicant_user_id": applicant,
                "status": "pending", "license_expiry_date": date.today() + timedelta(days=90)}),
        Result(),
        Result({"id": app_id, "status": "approved", "review_note": None, "reviewed_at": "now"}),
        Result(),
    ])
    result = await route.review_driver_application(
        app_id, route.DriverApplicationReview(status="approved"),
        {"user_id": str(admin_id)}, session
    )
    assert result["status"] == "approved"
    assert "insert into public.user_roles" in session.calls[1][0]
    assert "'driver'" in session.calls[1][0]
    assert "insert into public.audit_logs" in session.calls[3][0]
    assert session.commits == 1


@pytest.mark.asyncio
async def test_expired_license_cannot_be_approved():
    app_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = Session([Result({
        "id": app_id, "applicant_user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
        "status": "pending", "license_expiry_date": date.today()
    })])
    with pytest.raises(HTTPException) as error:
        await route.review_driver_application(
            app_id, route.DriverApplicationReview(status="approved"),
            {"user_id": "cccccccc-cccc-cccc-cccc-cccccccccccc"}, session
        )
    assert error.value.status_code == 409
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_already_reviewed_driver_application_cannot_be_reviewed_twice():
    app_id = UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
    session = Session([Result({"id": app_id, "status": "approved"})])
    with pytest.raises(HTTPException) as error:
        await route.review_driver_application(
            app_id, route.DriverApplicationReview(status="rejected"),
            {"user_id": "admin-1"}, session
        )
    assert error.value.status_code == 409
    assert len(session.calls) == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_unverified_email_cannot_apply_as_driver():
    session = Session([Result({"email": "driver@example.com", "email_confirmed_at": None})])
    with pytest.raises(HTTPException) as error:
        await route.require_verified_driver_applicant(
            {"user_id": "11111111-1111-1111-1111-111111111111"},
            {"email": "driver@example.com"}, session
        )
    assert error.value.status_code == 403

@pytest.mark.asyncio
async def test_concurrent_driver_application_insert_returns_conflict():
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
                raise IntegrityError("insert driver application", {}, UniqueViolation())
            return self.results.pop(0)

        async def rollback(self):
            self.rollbacks += 1

    session = FailingInsertSession()
    with pytest.raises(HTTPException) as error:
        await route.submit_driver_application(
            valid_payload(), {"user_id": "user-1"}, session
        )

    assert error.value.status_code == 409
    assert session.rollbacks == 1
    assert session.commits == 0

@pytest.mark.asyncio
async def test_admin_driver_application_status_filter_casts_asyncpg_parameter():
    session = Session([Result(rows=[{"id": "app-1", "status": "pending"}])])
    result = await route.list_driver_applications(
        status="pending",
        admin={"user_id": "admin-1"},
        session=session,
    )
    statement, params = session.calls[0]
    assert "cast(:status as text) is null" in statement
    assert "a.status::text = cast(:status as text)" in statement
    assert params == {"status": "pending"}
    assert result["items"] == [{"id": "app-1", "status": "pending"}]


@pytest.mark.asyncio
async def test_confirmed_phone_allows_driver_application_access():
    session = Session([Result({
        "email": None, "email_confirmed_at": None,
        "phone": "+251911111111", "phone_confirmed_at": "2026-12-17T10:00:00Z",
    })])
    user = {"user_id": "11111111-1111-1111-1111-111111111111"}
    result = await route.require_verified_driver_applicant(
        user, {"phone": "+251911111111"}, session
    )
    assert result["verified_phone"] == "+251911111111"
    assert result["verified_email"] is None


@pytest.mark.asyncio
async def test_confirmed_phone_must_match_authenticated_token():
    session = Session([Result({
        "email": None, "email_confirmed_at": None,
        "phone": "+251911111111", "phone_confirmed_at": "2026-12-17T10:00:00Z",
    })])
    with pytest.raises(HTTPException) as error:
        await route.require_verified_driver_applicant(
            {"user_id": "11111111-1111-1111-1111-111111111111"},
            {"phone": "+251922222222"}, session
        )
    assert error.value.status_code == 403
