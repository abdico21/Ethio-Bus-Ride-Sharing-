"""Real PostgreSQL race tests for the partial unique constraints used by booking and boarding.

These tests run against an isolated PostgreSQL service in CircleCI. They do not connect
to Supabase, Render, staging, or production databases.
"""
import asyncio
import os
import uuid

import asyncpg
import pytest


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


async def _race_insert(database_url, schema, sql, *args):
    connection = await asyncpg.connect(
        database_url,
        server_settings={"search_path": schema},
    )
    try:
        await _race_insert.barrier.wait()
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
        await admin.execute(
            f'''
            create unique index one_live_booking_per_seat
            on "{schema}".bookings (trip_id, seat_id)
            where status in ('pending', 'confirmed')
            '''
        )
    finally:
        await admin.close()

    trip_id = uuid.uuid4()
    seat_id = uuid.uuid4()
    _race_insert.barrier = asyncio.Barrier(2)
    results = await asyncio.gather(
        _race_insert(
            database_url,
            schema,
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'pending')",
            trip_id,
            seat_id,
        ),
        _race_insert(
            database_url,
            schema,
            "insert into bookings (trip_id, seat_id, status) values ($1, $2, 'pending')",
            trip_id,
            seat_id,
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
        await admin.execute(
            f'''
            create unique index ticket_scans_one_accepted_per_ticket_uidx
            on "{schema}".ticket_scans (ticket_id)
            where result = 'accepted'
            '''
        )
    finally:
        await admin.close()

    ticket_id = uuid.uuid4()
    _race_insert.barrier = asyncio.Barrier(2)
    results = await asyncio.gather(
        _race_insert(
            database_url,
            schema,
            "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
            ticket_id,
        ),
        _race_insert(
            database_url,
            schema,
            "insert into ticket_scans (ticket_id, result) values ($1, 'accepted')",
            ticket_id,
        ),
    )

    assert sorted(results) == ["conflict", "inserted"]
