import pytest
from fastapi import HTTPException
from uuid import UUID

from app.api.v1.routes import incidents


class FakeMappings:
    def __init__(self, row=None, rows=None):
        self.row = row
        self.rows = rows or []

    def first(self):
        return self.row

    def all(self):
        return self.rows


class FakeResult:
    def __init__(self, row=None, rows=None):
        self._row = row
        self._rows = rows or []

    def mappings(self):
        return FakeMappings(self._row, self._rows)


class FakeSession:
    def __init__(self, results=None):
        self.results = list(results or [])
        self.calls = []
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return self.results.pop(0) if self.results else FakeResult()

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_incident_report_rejects_non_participant_before_insert():
    session = FakeSession([FakeResult(row=None)])
    payload = incidents.IncidentCreate(
        trip_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        category="safety",
        severity="high",
        description="Unsafe driving reported",
    )

    with pytest.raises(HTTPException) as error:
        await incidents.report_incident(
            payload,
            {"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"},
            session,
        )

    assert error.value.status_code == 404
    assert len(session.calls) == 1
    assert "passenger_user_id = :user_id" in session.calls[0][0]
    assert session.calls[0][1]["user_id"] == "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"


@pytest.mark.asyncio
async def test_operator_incident_list_is_scoped_to_signed_in_owner():
    session = FakeSession([FakeResult(rows=[])])

    result = await incidents.operator_incidents(
        {"user_id": "operator-owner-123"},
        session,
        status=None,
        limit=25,
    )

    sql, params = session.calls[0]
    assert result == {"items": []}
    assert "op.owner_user_id = :user_id" in sql
    assert params["user_id"] == "operator-owner-123"
    assert params["limit"] == 25


@pytest.mark.asyncio
async def test_operator_cannot_acknowledge_incident_outside_owned_fleet():
    session = FakeSession([FakeResult(row=None)])

    with pytest.raises(HTTPException) as error:
        await incidents.operator_acknowledge_incident(
            UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            {"user_id": "operator-owner-123"},
            session,
        )

    sql, params = session.calls[0]
    assert error.value.status_code == 404
    assert "op.owner_user_id = :user_id" in sql
    assert params["user_id"] == "operator-owner-123"
    assert session.rollbacks == 1
    assert session.commits == 0
    assert len(session.calls) == 1


@pytest.mark.asyncio
async def test_incident_resolution_requires_note_before_database_write():
    session = FakeSession()

    with pytest.raises(HTTPException) as error:
        await incidents.update_incident_status(
            UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            incidents.IncidentStatusChange(status="resolved"),
            {"user_id": "admin-123"},
            session,
        )

    assert error.value.status_code == 422
    assert session.calls == []
    assert session.commits == 0
