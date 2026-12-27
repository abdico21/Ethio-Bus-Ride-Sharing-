"""PostgreSQL-backed shared-ride locking and ownership regression tests.

These tests create and drop isolated schemas in TEST_DATABASE_URL. They never
connect to staging or production. They reproduce the locking and ownership
predicates used by the shared-ride API; they are not HTTP endpoint tests.
"""
import asyncio
import os
import uuid

import asyncpg
import pytest
import pytest_asyncio


@pytest_asyncio.fixture
async def shared_ride_db():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("TEST_DATABASE_URL is not configured")

    schema = f"ci_shared_ride_{uuid.uuid4().hex}"
    admin = await asyncpg.connect(database_url)
    try:
        await admin.execute(f'create schema "{schema}"')
        await admin.execute(f'''
            create table "{schema}".operators (
                id uuid primary key, owner_user_id uuid not null
            );
            create table "{schema}".vehicles (
                id uuid primary key,
                operator_id uuid not null references "{schema}".operators(id),
                owner_user_id uuid not null,
                seat_capacity integer not null check (seat_capacity > 0)
            );
            create table "{schema}".shared_rides (
                id uuid primary key, driver_user_id uuid not null,
                vehicle_id uuid not null references "{schema}".vehicles(id),
                available_seats integer not null check (available_seats > 0),
                status text not null
            );
            create table "{schema}".ride_requests (
                id uuid primary key,
                ride_id uuid not null references "{schema}".shared_rides(id),
                passenger_user_id uuid not null,
                seats_requested integer not null check (seats_requested > 0),
                status text not null
            );
        ''')
        ids = {key: uuid.uuid4() for key in (
            "operator_a", "operator_b", "owner_a", "owner_b",
            "driver_a", "driver_b", "vehicle_a", "vehicle_b",
            "ride_a", "ride_b", "passenger_a", "passenger_b",
            "request_a", "request_b",
        )}
        await admin.execute(
            f'insert into "{schema}".operators values ($1,$2),($3,$4)',
            ids["operator_a"], ids["owner_a"], ids["operator_b"], ids["owner_b"],
        )
        await admin.execute(
            f'insert into "{schema}".vehicles values ($1,$2,$3,1),($4,$5,$6,1)',
            ids["vehicle_a"], ids["operator_a"], ids["owner_a"],
            ids["vehicle_b"], ids["operator_b"], ids["owner_b"],
        )
        await admin.execute(
            f'insert into "{schema}".shared_rides values ($1,$2,$3,1,$4),($5,$6,$7,1,$8)',
            ids["ride_a"], ids["driver_a"], ids["vehicle_a"], "published",
            ids["ride_b"], ids["driver_b"], ids["vehicle_b"], "published",
        )
        await admin.execute(
            f'insert into "{schema}".ride_requests values ($1,$2,$3,1,$4),($5,$6,$7,1,$8)',
            ids["request_a"], ids["ride_a"], ids["passenger_a"], "requested",
            ids["request_b"], ids["ride_a"], ids["passenger_b"], "requested",
        )
        yield database_url, schema, ids
    finally:
        await admin.execute(f'drop schema if exists "{schema}" cascade')
        await admin.close()


@pytest.mark.asyncio
async def test_concurrent_driver_acceptance_cannot_overbook_one_seat(shared_ride_db):
    database_url, schema, ids = shared_ride_db
    barrier = asyncio.Barrier(2)

    async def accept(request_id):
        connection = await asyncpg.connect(
            database_url, server_settings={"search_path": schema}
        )
        try:
            await barrier.wait()
            async with connection.transaction():
                ride = await connection.fetchrow(
                    """
                    select r.id, r.available_seats
                    from shared_rides r
                    join ride_requests q on q.ride_id = r.id
                    where q.id = $1 and r.driver_user_id = $2
                    for update of r, q
                    """,
                    request_id, ids["driver_a"],
                )
                if ride is None:
                    return "not_found"
                allocated = await connection.fetchval(
                    """
                    select coalesce(sum(seats_requested), 0)::int
                    from ride_requests
                    where ride_id = $1 and status = 'accepted'
                    """,
                    ride["id"],
                )
                if allocated + 1 > ride["available_seats"]:
                    return "capacity_conflict"
                await connection.execute(
                    "update ride_requests set status = 'accepted' where id = $1 and status = 'requested'",
                    request_id,
                )
                return "accepted"
        finally:
            await connection.close()

    outcomes = await asyncio.gather(
        accept(ids["request_a"]), accept(ids["request_b"])
    )
    assert sorted(outcomes) == ["accepted", "capacity_conflict"]

    check = await asyncpg.connect(
        database_url, server_settings={"search_path": schema}
    )
    try:
        accepted = await check.fetchval(
            "select coalesce(sum(seats_requested), 0) from ride_requests where ride_id = $1 and status = 'accepted'",
            ids["ride_a"],
        )
        assert accepted == 1
    finally:
        await check.close()


@pytest.mark.asyncio
async def test_driver_and_operator_oversight_are_scoped_to_their_own_rides(shared_ride_db):
    database_url, schema, ids = shared_ride_db
    connection = await asyncpg.connect(
        database_url, server_settings={"search_path": schema}
    )
    try:
        driver_rows = await connection.fetch(
            "select id from shared_rides where driver_user_id = $1",
            ids["driver_a"],
        )
        operator_rows = await connection.fetch(
            """
            select r.id
            from shared_rides r
            join vehicles v on v.id = r.vehicle_id
            join operators o on o.id = v.operator_id
            where o.owner_user_id = $1
            """,
            ids["owner_a"],
        )
        assert [row["id"] for row in driver_rows] == [ids["ride_a"]]
        assert [row["id"] for row in operator_rows] == [ids["ride_a"]]
        assert ids["ride_b"] not in [row["id"] for row in driver_rows]
        assert ids["ride_b"] not in [row["id"] for row in operator_rows]
    finally:
        await connection.close()
