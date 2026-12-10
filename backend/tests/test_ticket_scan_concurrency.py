"""Regression tests for one-time QR admission and concurrent duplicate scans.

The HTTP test covers the route's duplicate response. The PostgreSQL test exercises
row-lock serialization plus the accepted-scan partial unique index in an isolated
schema; it is not a full production-schema migration test.
"""
import asyncio
import os
import uuid

import pytest


@pytest.mark.asyncio
async def test_ticket_scan_returns_duplicate_when_ticket_was_already_accepted(monkeypatch):
    import httpx
    from fastapi import FastAPI

    from app.api.v1.routes import tickets
    from app.core.auth import require_current_user
    from app.core.db import get_session

    user_id = "cccccccc-cccc-cccc-cccc-cccccccccccc"
    qr_payload = '{"claims":{"booking_id":"booking-1","ticket_code":"PUBLIC-1"}}'
    monkeypatch.setattr(tickets.settings, "ticket_signing_secret", "s" * 32)
    monkeypatch.setattr(tickets, "verify_signed_qr_payload", lambda payload, secret: True)

    ticket_row = {
        "ticket_id": "ticket-1",
        "booking_id": "booking-1",
        "public_ticket_code": "PUBLIC-1",
        "qr_payload": qr_payload,
        "revoked_at": None,
        "booking_status": "confirmed",
        "trip_id": "trip-1",
        "trip_status": "boarding",
        "driver_user_id": user_id,
        "vehicle_status": "verified",
        "operator_id": "operator-1",
        "operator_owner_user_id": "operator-owner",
    }

    class MappingResult:
        def __init__(self, row):
            self.row = row

        def first(self):
            return self.row

    class Result:
        def __init__(self, row=None):
            self.row = row

        def mappings(self):
            return MappingResult(self.row)

        def first(self):
            return self.row

    class Session:
        def __init__(self):
            self.statements = []
            self.commits = 0
            self.rollbacks = 0

        async def execute(self, statement, params):
            sql = str(statement).lower()
            self.statements.append((sql, params))
            if "from public.tickets t" in sql:
                return Result(ticket_row)
            if "select id from public.ticket_scans" in sql:
                return Result({"id": "accepted-scan-1"})
            return Result()

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = Session()
    app = FastAPI()
    app.include_router(tickets.router, prefix="/tickets")

    async def user_override():
        return {
            "user_id": user_id,
            "account_status": "active",
            "roles": ["driver"],
        }

    async def session_override():
        return session

    app.dependency_overrides[require_current_user] = user_override
    app.dependency_overrides[get_session] = session_override

    async with httpx.AsyncClient(
        transport=httpx.ASGITransport(app=app), base_url="http://test"
    ) as client:
        response = await client.post(
            "/tickets/scan",
            json={"qr_payload": qr_payload, "device_id": "scanner-1"},
        )

    assert response.status_code == 200
    assert response.json() == {
        "result": "duplicate",
        "reason": "ticket_already_used",
        "ticket_code": "PUBLIC-1",
    }
    assert any("values (:ticket_id, :scanned_by, 'duplicate', :device_id)" in sql
               for sql, _ in session.statements)
    assert not any("values (:ticket_id, :scanned_by, 'accepted', :device_id)" in sql
                   for sql, _ in session.statements)
    assert session.commits == 1
    assert session.rollbacks == 0


@pytest.mark.asyncio
async def test_postgres_concurrent_ticket_scans_accept_exactly_one( ):
    """Two concurrent scans serialize on the ticket row; only one is accepted."""
    import asyncpg

    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("TEST_DATABASE_URL is not configured")

    schema = f"ci_ticket_scan_{uuid.uuid4().hex}"
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(f'create schema "{schema}"')
        await admin.execute(f'''
            create table "{schema}".tickets (
                id uuid primary key
            );
            create table "{schema}".ticket_scans (
                id bigserial primary key,
                ticket_id uuid not null references "{schema}".tickets(id),
                result text not null
            );
            create unique index ticket_scans_one_accepted_per_ticket_uidx
                on "{schema}".ticket_scans(ticket_id) where result = 'accepted';
        ''')
        ticket_id = uuid.uuid4()
        await admin.execute(f'insert into "{schema}".tickets(id) values ($1)', ticket_id)

        async def scan():
            connection = await asyncpg.connect(database_url)
            try:
                async with connection.transaction():
                    await connection.execute(
                        f'set search_path to "{schema}", public'
                    )
                    await connection.fetchrow(
                        'select id from tickets where id = $1 for update', ticket_id
                    )
                    accepted = await connection.fetchval(
                        "select exists(select 1 from ticket_scans where ticket_id = $1 and result = 'accepted')",
                        ticket_id,
                    )
                    result = "duplicate" if accepted else "accepted"
                    await connection.execute(
                        "insert into ticket_scans(ticket_id, result) values($1, $2)",
                        ticket_id, result,
                    )
                    # Keep the row lock long enough for the other transaction
                    # to contend on it, without using timing as the assertion.
                    await asyncio.sleep(0.05)
                    return result
            finally:
                await connection.close()

        outcomes = await asyncio.gather(scan(), scan())
        counts = await admin.fetchrow(
            f'''select
                    count(*) filter (where result = 'accepted') as accepted,
                    count(*) filter (where result = 'duplicate') as duplicate
                from "{schema}".ticket_scans where ticket_id = $1''',
            ticket_id,
        )
        assert sorted(outcomes) == ["accepted", "duplicate"]
        assert counts["accepted"] == 1
        assert counts["duplicate"] == 1
    finally:
        await admin.execute(f'drop schema if exists "{schema}" cascade')
        await admin.close()
