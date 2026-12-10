"""PostgreSQL concurrency tests for the exact partial indexes in shipped migrations.

These tests use a disposable schema in CircleCI; they never connect to staging or production.
"""
import asyncio
import os
import re
import uuid
from pathlib import Path

import asyncpg
import pytest


ROOT = Path(__file__).resolve().parents[2]
MIGRATIONS = ROOT / "supabase" / "migrations"


def migration_index(filename: str, index_name: str, table_name: str, schema: str) -> str:
    sql = (MIGRATIONS / filename).read_text(encoding="utf-8")
    match = re.search(
        rf"create\s+unique\s+index\s+(?:if\s+not\s+exists\s+)?{re.escape(index_name)}"
        rf"\s+on\s+public\.{re.escape(table_name)}\s*\([^;]+?;",
        sql,
        flags=re.IGNORECASE | re.DOTALL,
    )
    if not match:
        raise AssertionError(f"Could not find {index_name} in {filename}")
    statement = match.group(0)
    return re.sub(
        rf"on\s+public\.{re.escape(table_name)}",
        f'on "{schema}".{table_name}',
        statement,
        flags=re.IGNORECASE,
    )


@pytest.fixture
async def isolated_schema():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("TEST_DATABASE_URL is not configured")

    schema = f"ci_concurrency_{uuid.uuid4().hex}"
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(f'create schema "{schema}"')
        yield database_url, schema
    finally:
        await admin.execute(f'drop schema if exists "{schema}" cascade')
        await admin.close()


async def race_insert(database_url, schema, sql, *args):
    connection = await asyncpg.connect(
        database_url,
        server_settings={"search_path": schema},
    )
    try:
        await race_insert.barrier.wait()
        await connection.execute(sql, *args)
        return "inserted"
    except asyncpg.UniqueViolationError:
        return "conflict"
    finally:
        await connection.close()


@pytest.mark.asyncio
async def test_two_passengers_cannot_hold_the_same_seat_concurrently(isolated_schema):
    database_url, schema = isolated_schema
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(
            f'''
            create table "{schema}".bookings (
                trip_id uuid not null,
                seat_id uuid not null,
                status text not null
            )
            '''
        )
        await admin.execute(migration_index(
            "20261204194602_0001_core_transport_schema.sql",
            "one_live_booking_per_seat",
            "bookings",
            schema,
        ))
    finally:
        await admin.close()

    race_insert.barrier = asyncio.Barrier(2)
    results = await asyncio.gather(
        race_insert(
            database_url, schema,
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'pending')",
            uuid.UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            uuid.UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        ),
        race_insert(
            database_url, schema,
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'pending')",
            uuid.UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
            uuid.UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"),
        ),
    )
    assert sorted(results) == ["conflict", "inserted"]


@pytest.mark.asyncio
async def test_two_devices_cannot_accept_the_same_ticket_concurrently(isolated_schema):
    database_url, schema = isolated_schema
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(
            f'''
            create table "{schema}".ticket_scans (
                ticket_id uuid not null,
                result text not null
            )
            '''
        )
        await admin.execute(migration_index(
            "20261204202257_0005_ticket_scan_hardening.sql",
            "ticket_scans_one_accepted_per_ticket_uidx",
            "ticket_scans",
            schema,
        ))
    finally:
        await admin.close()

    ticket_id = uuid.UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
    race_insert.barrier = asyncio.Barrier(2)
    results = await asyncio.gather(
        race_insert(
            database_url, schema,
            "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
            ticket_id,
        ),
        race_insert(
            database_url, schema,
            "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
            ticket_id,
        ),
    )
    assert sorted(results) == ["conflict", "inserted"]


@pytest.mark.asyncio
async def test_cancelled_booking_releases_the_seat_for_a_new_passenger(isolated_schema):
    database_url, schema = isolated_schema
    admin = await asyncpg.connect(
        database_url,
        server_settings={"search_path": schema},
    )
    try:
        await admin.execute(
            f'''
            create table "{schema}".bookings (
                trip_id uuid not null,
                seat_id uuid not null,
                status text not null
            )
            '''
        )
        await admin.execute(migration_index(
            "20261204194602_0001_core_transport_schema.sql",
            "one_live_booking_per_seat",
            "bookings",
            schema,
        ))
        trip_id = uuid.UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")
        seat_id = uuid.UUID("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")
        await admin.execute(
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'pending')",
            trip_id,
            seat_id,
        )
        await admin.execute(
            "update bookings set status = 'cancelled' where trip_id = $1 and seat_id = $2",
            trip_id,
            seat_id,
        )
        await admin.execute(
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'confirmed')",
            trip_id,
            seat_id,
        )
        count = await admin.fetchval(
            "select count(*) from bookings where trip_id = $1 and seat_id = $2",
            trip_id,
            seat_id,
        )
        assert count == 2
    finally:
        await admin.close()


@pytest.mark.asyncio
async def test_duplicate_and_rejected_scans_remain_auditable_after_acceptance(isolated_schema):
    database_url, schema = isolated_schema
    admin = await asyncpg.connect(
        database_url,
        server_settings={"search_path": schema},
    )
    try:
        await admin.execute(
            f'''
            create table "{schema}".ticket_scans (
                ticket_id uuid not null,
                result text not null
            )
            '''
        )
        await admin.execute(migration_index(
            "20261204202257_0005_ticket_scan_hardening.sql",
            "ticket_scans_one_accepted_per_ticket_uidx",
            "ticket_scans",
            schema,
        ))
        ticket_id = uuid.UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")
        await admin.execute(
            "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
            ticket_id,
        )
        await admin.execute(
            "insert into ticket_scans (ticket_id, result) values ($1, 'duplicate')",
            ticket_id,
        )
        await admin.execute(
            "insert into ticket_scans (ticket_id, result) values ($1, 'rejected')",
            ticket_id,
        )
        with pytest.raises(asyncpg.UniqueViolationError):
            await admin.execute(
                "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
                ticket_id,
            )
        count = await admin.fetchval(
            "select count(*) from ticket_scans where ticket_id = $1",
            ticket_id,
        )
        assert count == 3
    finally:
        await admin.close()

@pytest.mark.asyncio
async def test_refund_references_are_unique_after_case_and_whitespace_normalization(isolated_schema):
    database_url, schema = isolated_schema
    admin = await asyncpg.connect(
        database_url,
        server_settings={"search_path": schema},
    )
    try:
        await admin.execute(
            f'''
            create table "{schema}".booking_cancellation_requests (
                id uuid primary key,
                refund_reference text
            )
            '''
        )
        await admin.execute(migration_index(
            "20261210110914_unique_refund_reference.sql",
            "booking_cancellation_refund_reference_unique",
            "booking_cancellation_requests",
            schema,
        ))
        await admin.execute(
            "insert into booking_cancellation_requests (id, refund_reference) values ($1, $2)",
            uuid.UUID("dddddddd-dddd-dddd-dddd-dddddddddddd"),
            " BANK-REF-001 ",
        )
        with pytest.raises(asyncpg.UniqueViolationError):
            await admin.execute(
                "insert into booking_cancellation_requests (id, refund_reference) values ($1, $2)",
                uuid.UUID("eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee"),
                "bank-ref-001",
            )
        await admin.execute(
            "insert into booking_cancellation_requests (id, refund_reference) values ($1, null)",
            uuid.UUID("ffffffff-ffff-ffff-ffff-ffffffffffff"),
        )
        await admin.execute(
            "insert into booking_cancellation_requests (id, refund_reference) values ($1, null)",
            uuid.UUID("99999999-9999-9999-9999-999999999999"),
        )
        count = await admin.fetchval(
            "select count(*) from booking_cancellation_requests where refund_reference is null"
        )
        assert count == 2
    finally:
        await admin.close()
