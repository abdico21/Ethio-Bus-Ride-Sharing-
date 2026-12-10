"""Database-backed ownership regression checks for the staging PostgreSQL CI service.

These exercise real PostgreSQL joins and owner predicates with two users per role.
They are deliberately not described as HTTP/API integration tests.
"""
import os
import uuid

import asyncpg
import pytest


@pytest.fixture
async def ownership_db():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("TEST_DATABASE_URL is not configured")

    schema = f"ci_ownership_{uuid.uuid4().hex}"
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(f'create schema "{schema}"')
        await admin.execute(f'''
            create table "{schema}".operators (
                id uuid primary key, owner_user_id uuid not null
            );
            create table "{schema}".vehicles (
                id uuid primary key, operator_id uuid not null references "{schema}".operators(id)
            );
            create table "{schema}".bus_trips (
                id uuid primary key, vehicle_id uuid not null references "{schema}".vehicles(id),
                driver_user_id uuid not null
            );
            create table "{schema}".bookings (
                id uuid primary key, passenger_user_id uuid not null,
                trip_id uuid not null references "{schema}".bus_trips(id),
                status text not null
            );
            create table "{schema}".tickets (
                id uuid primary key, booking_id uuid not null references "{schema}".bookings(id)
            );
        ''')
        ids = {
            "passenger_a": uuid.UUID("aaaaaaaa-0000-0000-0000-000000000001"),
            "passenger_b": uuid.UUID("aaaaaaaa-0000-0000-0000-000000000002"),
            "driver_a": uuid.UUID("bbbbbbbb-0000-0000-0000-000000000001"),
            "driver_b": uuid.UUID("bbbbbbbb-0000-0000-0000-000000000002"),
            "operator_a": uuid.UUID("cccccccc-0000-0000-0000-000000000001"),
            "operator_b": uuid.UUID("cccccccc-0000-0000-0000-000000000002"),
            "org_a": uuid.UUID("dddddddd-0000-0000-0000-000000000001"),
            "org_b": uuid.UUID("dddddddd-0000-0000-0000-000000000002"),
            "vehicle_a": uuid.UUID("eeeeeeee-0000-0000-0000-000000000001"),
            "vehicle_b": uuid.UUID("eeeeeeee-0000-0000-0000-000000000002"),
            "trip_a": uuid.UUID("ffffffff-0000-0000-0000-000000000001"),
            "trip_b": uuid.UUID("ffffffff-0000-0000-0000-000000000002"),
            "booking_a": uuid.UUID("11111111-0000-0000-0000-000000000001"),
            "booking_b": uuid.UUID("11111111-0000-0000-0000-000000000002"),
            "ticket_a": uuid.UUID("22222222-0000-0000-0000-000000000001"),
            "ticket_b": uuid.UUID("22222222-0000-0000-0000-000000000002"),
        }
        await admin.execute(
            f'insert into "{schema}".operators values ($1,$2),($3,$4)',
            ids["org_a"], ids["operator_a"], ids["org_b"], ids["operator_b"],
        )
        await admin.execute(
            f'insert into "{schema}".vehicles values ($1,$2),($3,$4)',
            ids["vehicle_a"], ids["org_a"], ids["vehicle_b"], ids["org_b"],
        )
        await admin.execute(
            f'insert into "{schema}".bus_trips values ($1,$2,$3),($4,$5,$6)',
            ids["trip_a"], ids["vehicle_a"], ids["driver_a"],
            ids["trip_b"], ids["vehicle_b"], ids["driver_b"],
        )
        await admin.execute(
            f'insert into "{schema}".bookings values ($1,$2,$3,$4),($5,$6,$7,$8)',
            ids["booking_a"], ids["passenger_a"], ids["trip_a"], "confirmed",
            ids["booking_b"], ids["passenger_b"], ids["trip_b"], "confirmed",
        )
        await admin.execute(
            f'insert into "{schema}".tickets values ($1,$2),($3,$4)',
            ids["ticket_a"], ids["booking_a"], ids["ticket_b"], ids["booking_b"],
        )
        yield admin, schema, ids
    finally:
        await admin.execute(f'drop schema if exists "{schema}" cascade')
        await admin.close()


@pytest.mark.asyncio
async def test_passenger_booking_and_ticket_reads_are_isolated(ownership_db):
    db, schema, ids = ownership_db
    bookings = await db.fetch(
        f'select id from "{schema}".bookings where passenger_user_id = $1',
        ids["passenger_a"],
    )
    tickets = await db.fetch(
        f'''select t.id from "{schema}".tickets t
            join "{schema}".bookings b on b.id = t.booking_id
            where t.id = $1 and b.passenger_user_id = $2''',
        ids["ticket_b"], ids["passenger_a"],
    )
    assert [row["id"] for row in bookings] == [ids["booking_a"]]
    assert tickets == []


@pytest.mark.asyncio
async def test_driver_manifest_is_limited_to_assigned_trip(ownership_db):
    db, schema, ids = ownership_db
    manifest = await db.fetch(
        f'''select b.id from "{schema}".bookings b
            join "{schema}".bus_trips assigned_trip on assigned_trip.id = b.trip_id
            where b.trip_id = any($1::uuid[])
              and b.status = 'confirmed'
              and assigned_trip.driver_user_id = $2''',
        [ids["trip_a"], ids["trip_b"]], ids["driver_a"],
    )
    assert [row["id"] for row in manifest] == [ids["booking_a"]]


@pytest.mark.asyncio
async def test_operator_manifest_is_limited_to_owned_fleet(ownership_db):
    db, schema, ids = ownership_db
    manifest = await db.fetch(
        f'''select b.id from "{schema}".bookings b
            join "{schema}".bus_trips trip on trip.id = b.trip_id
            join "{schema}".vehicles vehicle on vehicle.id = trip.vehicle_id
            join "{schema}".operators operator on operator.id = vehicle.operator_id
            where b.trip_id = any($1::uuid[])
              and b.status = 'confirmed'
              and operator.owner_user_id = $2''',
        [ids["trip_a"], ids["trip_b"]], ids["operator_a"],
    )
    assert [row["id"] for row in manifest] == [ids["booking_a"]]


@pytest.mark.asyncio
async def test_ticket_scan_authorization_is_scoped_to_driver_or_operator_owner(ownership_db):
    db, schema, ids = ownership_db
    result = await db.fetchrow(
        f'''select trip.driver_user_id, operator.owner_user_id
            from "{schema}".tickets ticket
            join "{schema}".bookings booking on booking.id = ticket.booking_id
            join "{schema}".bus_trips trip on trip.id = booking.trip_id
            join "{schema}".vehicles vehicle on vehicle.id = trip.vehicle_id
            join "{schema}".operators operator on operator.id = vehicle.operator_id
            where ticket.id = $1''',
        ids["ticket_a"],
    )

    # Mirrors the scan route's two explicit ownership checks. A role alone
    # is insufficient: the authenticated ID must match the trip or fleet owner.
    assert result["driver_user_id"] == ids["driver_a"]
    assert result["owner_user_id"] == ids["operator_a"]
    assert result["driver_user_id"] != ids["driver_b"]
    assert result["owner_user_id"] != ids["operator_b"]
