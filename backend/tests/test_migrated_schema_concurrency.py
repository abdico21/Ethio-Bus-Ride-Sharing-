"""Migration-backed PostgreSQL concurrency tests for the booking lifecycle.

These tests run only against the clean Supabase database in the
supabase-migration-validation CircleCI job. They exercise the real public schema
and reproduce the endpoint transaction/locking SQL; they are not HTTP/auth tests.
"""
import asyncio
import os
import uuid

import pytest


async def _database_or_skip():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("TEST_DATABASE_URL is not configured")
    import asyncpg

    connection = await asyncpg.connect(database_url)
    has_schema = await connection.fetchval(
        "select to_regclass('public.booking_cancellation_requests') is not null"
    )
    if not has_schema:
        await connection.close()
        pytest.skip("The full Supabase migration schema is not installed")
    return connection, asyncpg, database_url


async def _seed_case(connection, *, with_booking):
    """Create isolated FK-valid records through the real Supabase auth trigger."""
    ids = {key: uuid.uuid4() for key in (
        "passenger", "driver", "operator_owner", "operator", "vehicle",
        "route", "trip", "seat", "booking", "payment", "ticket", "request",
    )}
    suffix = uuid.uuid4().hex
    for key in ("passenger", "driver", "operator_owner"):
        user_id = ids[key]
        await connection.execute(
            """
            insert into auth.users
                (id, aud, role, email, encrypted_password, email_confirmed_at,
                 raw_app_meta_data, raw_user_meta_data)
            values ($1, 'authenticated', 'authenticated', $2, '',
                    now(), '{}'::jsonb, jsonb_build_object('full_name', $3::text))
            """,
            user_id, f"{key}-{suffix}@test.invalid", f"Concurrency {key}",
        )
        await connection.execute(
            "update public.profiles set status = 'active' where id = $1",
            user_id,
        )

    await connection.execute(
        "insert into public.user_roles(user_id, role) values ($1, 'driver'), ($2, 'operator')",
        ids["driver"], ids["operator_owner"],
    )
    await connection.execute(
        """
        insert into public.operators
            (id, owner_user_id, legal_name, display_name, status)
        values ($1, $2, $3, $3, 'active')
        """,
        ids["operator"], ids["operator_owner"], f"Concurrency Operator {suffix}",
    )
    await connection.execute(
        """
        insert into public.vehicles
            (id, operator_id, owner_user_id, plate_number, vehicle_type, seat_capacity, status)
        values ($1, $2, $3, $4, 'bus', 1, 'verified')
        """,
        ids["vehicle"], ids["operator"], ids["operator_owner"], f"TEST-{suffix[:10]}",
    )
    city_id = await connection.fetchval(
        "insert into public.cities(name, region) values ($1, 'Test') returning id",
        f"Concurrency City {suffix}",
    )
    origin_id = await connection.fetchval(
        "insert into public.stations(city_id, name) values ($1, $2) returning id",
        city_id, f"Origin {suffix}",
    )
    destination_id = await connection.fetchval(
        "insert into public.stations(city_id, name) values ($1, $2) returning id",
        city_id, f"Destination {suffix}",
    )
    await connection.execute(
        """
        insert into public.routes(id, operator_id, origin_station_id, destination_station_id, distance_km)
        values ($1, $2, $3, $4, 10)
        """,
        ids["route"], ids["operator"], origin_id, destination_id,
    )
    await connection.execute(
        """
        insert into public.bus_trips
            (id, route_id, vehicle_id, driver_user_id, departure_at, fare_minor, status)
        values ($1, $2, $3, $4, now() + interval '3 hours', 25000, $5::public.trip_status)
        """,
        ids["trip"], ids["route"], ids["vehicle"], ids["driver"],
        "boarding" if with_booking else "scheduled",
    )
    await connection.execute(
        "insert into public.trip_seats(id, trip_id, seat_code) values ($1, $2, 'A1')",
        ids["seat"], ids["trip"],
    )

    if with_booking:
        await connection.execute(
            """
            insert into public.bookings
                (id, passenger_user_id, trip_id, seat_id, status, amount_minor, idempotency_key)
            values ($1, $2, $3, $4, 'confirmed', 25000, $5)
            """,
            ids["booking"], ids["passenger"], ids["trip"], ids["seat"], f"seed-{suffix}",
        )
        await connection.execute(
            """
            insert into public.payments
                (id, booking_id, payer_user_id, provider, provider_reference, status, amount_minor)
            values ($1, $2, $3, 'test', $4, 'succeeded', 25000)
            """,
            ids["payment"], ids["booking"], ids["passenger"], f"payment-{suffix}",
        )
        await connection.execute(
            """
            insert into public.tickets(id, booking_id, public_ticket_code, qr_payload)
            values ($1, $2, $3, $4)
            """,
            ids["ticket"], ids["booking"], f"T-{suffix}", '{"claims":{"test":true}}',
        )
        await connection.execute(
            """
            insert into public.booking_cancellation_requests
                (id, booking_id, payment_id, passenger_user_id, reason,
                 status, refund_amount_minor, currency, reviewed_at)
            values ($1, $2, $3, $4, 'Concurrency test refund',
                    'approved', 25000, 'ETB', now())
            """,
            ids["request"], ids["booking"], ids["payment"], ids["passenger"],
        )
    ids["city"] = city_id
    ids["origin"] = origin_id
    ids["destination"] = destination_id
    return ids


async def _cleanup_case(connection, ids, *, with_booking):
    if with_booking:
        await connection.execute(
            "delete from public.booking_cancellation_requests where id = $1", ids["request"]
        )
        await connection.execute("delete from public.ticket_scans where ticket_id = $1", ids["ticket"])
        await connection.execute("delete from public.tickets where id = $1", ids["ticket"])
        await connection.execute("delete from public.payments where id = $1", ids["payment"])
        await connection.execute("delete from public.bookings where id = $1", ids["booking"])
    else:
        # The race test may have committed a booking; remove it before deleting the trip.
        await connection.execute("delete from public.bookings where trip_id = $1", ids["trip"])
    await connection.execute("delete from public.bus_trips where id = $1", ids["trip"])
    await connection.execute("delete from public.routes where id = $1", ids["route"])
    await connection.execute("delete from public.vehicles where id = $1", ids["vehicle"])
    await connection.execute("delete from public.operators where id = $1", ids["operator"])
    await connection.execute("delete from public.stations where id in ($1, $2)", ids["origin"], ids["destination"])
    await connection.execute("delete from public.cities where id = $1", ids["city"])
    await connection.execute(
        "delete from auth.users where id = any($1::uuid[])",
        [ids["passenger"], ids["driver"], ids["operator_owner"]],
    )


@pytest.mark.asyncio
async def test_real_schema_ticket_scan_serializes_with_refund_completion():
    """Either boarding wins and refund is blocked, or refund wins and scan is rejected."""
    admin, asyncpg, database_url = await _database_or_skip()
    ids = None
    try:
        ids = await _seed_case(admin, with_booking=True)

        async def scan():
            connection = await asyncpg.connect(database_url)
            try:
                async with connection.transaction():
                    await connection.execute("set local lock_timeout = '5s'")
                    ticket = await connection.fetchrow(
                        """
                        select t.id as ticket_id, t.revoked_at,
                               b.status::text as booking_status,
                               bt.status::text as trip_status,
                               v.status::text as vehicle_status,
                               op.owner_user_id
                        from public.tickets t
                        join public.bookings b on b.id = t.booking_id
                        join public.bus_trips bt on bt.id = b.trip_id
                        join public.vehicles v on v.id = bt.vehicle_id
                        left join public.operators op on op.id = v.operator_id
                        where t.id = $1 and t.booking_id = $2
                        for update of t, b, bt, v
                        """,
                        ids["ticket"], ids["booking"],
                    )
                    if ticket is None:
                        return "missing"
                    await connection.fetchrow(
                        "select id from public.operators where id = $1 and owner_user_id = $2 for update",
                        ids["operator"], ids["operator_owner"],
                    )
                    if ticket["revoked_at"] is not None or ticket["booking_status"] != "confirmed" or ticket["trip_status"] not in ("boarding", "in_progress") or ticket["vehicle_status"] != "verified":
                        return "rejected"
                    accepted = await connection.fetchval(
                        "select exists(select 1 from public.ticket_scans where ticket_id = $1 and result = 'accepted')",
                        ids["ticket"],
                    )
                    if accepted:
                        return "duplicate"
                    await connection.execute(
                        "insert into public.ticket_scans(ticket_id, scanned_by, result) values ($1, $2, 'accepted')",
                        ids["ticket"], ids["operator_owner"],
                    )
                    await asyncio.sleep(0.05)
                    return "accepted"
            finally:
                await connection.close()

        async def complete_refund():
            connection = await asyncpg.connect(database_url)
            try:
                async with connection.transaction():
                    await connection.execute("set local lock_timeout = '5s'")
                    request = await connection.fetchrow(
                        "select id, booking_id, payment_id from public.booking_cancellation_requests where id = $1 for update",
                        ids["request"],
                    )
                    await connection.fetch(
                        "select id from public.tickets where booking_id = $1 for update",
                        request["booking_id"],
                    )
                    booking = await connection.fetchrow(
                        "select status::text as status from public.bookings where id = $1 for update",
                        request["booking_id"],
                    )
                    payment = await connection.fetchrow(
                        "select status::text as status from public.payments where id = $1 for update",
                        request["payment_id"],
                    )
                    scanned = await connection.fetchval(
                        """
                        select exists (
                            select 1 from public.tickets t
                            join public.ticket_scans s on s.ticket_id = t.id
                            where t.booking_id = $1 and s.result = 'accepted'
                        )
                        """,
                        request["booking_id"],
                    )
                    if booking["status"] != "confirmed" or payment["status"] != "succeeded" or scanned:
                        return "blocked"
                    await connection.execute(
                        "update public.payments set status = 'refunded', updated_at = now() where id = $1",
                        request["payment_id"],
                    )
                    await connection.execute(
                        "update public.bookings set status = 'refunded', updated_at = now() where id = $1",
                        request["booking_id"],
                    )
                    await connection.execute(
                        "update public.tickets set revoked_at = coalesce(revoked_at, now()) where booking_id = $1",
                        request["booking_id"],
                    )
                    await connection.execute(
                        """
                        update public.booking_cancellation_requests
                        set status = 'completed', refund_reference = $2, completed_at = now()
                        where id = $1
                        """,
                        ids["request"], f"REF-{uuid.uuid4().hex[:12]}",
                    )
                    await asyncio.sleep(0.05)
                    return "completed"
            finally:
                await connection.close()

        outcomes = await asyncio.gather(scan(), complete_refund())
        final = await admin.fetchrow(
            """
            select b.status::text as booking_status, p.status::text as payment_status,
                   r.status as request_status,
                   (select count(*) from public.ticket_scans s
                    where s.ticket_id = t.id and s.result = 'accepted') as accepted_scans
            from public.bookings b
            join public.payments p on p.booking_id = b.id
            join public.tickets t on t.booking_id = b.id
            join public.booking_cancellation_requests r on r.booking_id = b.id
            where b.id = $1
            """,
            ids["booking"],
        )
        assert sorted(outcomes) in (["accepted", "blocked"], ["completed", "rejected"])
        if outcomes[1] == "completed" or outcomes[0] == "completed":
            assert final["booking_status"] == "refunded"
            assert final["payment_status"] == "refunded"
            assert final["request_status"] == "completed"
            assert final["accepted_scans"] == 0
        else:
            assert final["booking_status"] == "confirmed"
            assert final["payment_status"] == "succeeded"
            assert final["request_status"] == "approved"
            assert final["accepted_scans"] == 1
    finally:
        if ids:
            await _cleanup_case(admin, ids, with_booking=True)
        await admin.close()


@pytest.mark.asyncio
async def test_real_schema_booking_creation_serializes_with_trip_cancellation():
    """No pending booking may be created for a trip that has been cancelled."""
    admin, asyncpg, database_url = await _database_or_skip()
    ids = None
    try:
        ids = await _seed_case(admin, with_booking=False)

        async def create_booking():
            connection = await asyncpg.connect(database_url)
            try:
                async with connection.transaction():
                    await connection.execute("set local lock_timeout = '5s'")
                    seat = await connection.fetchrow(
                        """
                        select s.id, s.trip_id, s.active,
                               t.fare_minor, t.currency, t.status::text as trip_status,
                               t.departure_at
                        from public.trip_seats s
                        join public.bus_trips t on t.id = s.trip_id
                        join public.vehicles v on v.id = t.vehicle_id and v.status = 'verified'
                        join public.routes r on r.id = t.route_id and r.active = true
                        where s.id = $1 and s.trip_id = $2
                        for update of s, t, v, r
                        """,
                        ids["seat"], ids["trip"],
                    )
                    if seat is None or not seat["active"] or seat["trip_status"] not in ("scheduled", "boarding"):
                        return "unavailable"
                    await connection.execute(
                        """
                        insert into public.bookings
                            (passenger_user_id, trip_id, seat_id, amount_minor, currency, idempotency_key)
                        values ($1, $2, $3, $4, $5, $6)
                        """,
                        ids["passenger"], ids["trip"], ids["seat"], seat["fare_minor"],
                        seat["currency"], f"race-{uuid.uuid4().hex}",
                    )
                    await asyncio.sleep(0.05)
                    return "created"
            finally:
                await connection.close()

        async def cancel_trip():
            connection = await asyncpg.connect(database_url)
            try:
                async with connection.transaction():
                    await connection.execute("set local lock_timeout = '5s'")
                    trip = await connection.fetchrow(
                        "select status::text as status from public.bus_trips where id = $1 for update",
                        ids["trip"],
                    )
                    active = await connection.fetchval(
                        """
                        select count(*)::int from public.bookings b
                        where b.trip_id = $1 and (
                            b.status = 'confirmed'
                            or (b.status = 'pending' and b.created_at >= now() - interval '10 minutes')
                        )
                        """,
                        ids["trip"],
                    )
                    if active:
                        return "blocked"
                    await connection.execute(
                        "update public.bus_trips set status = 'cancelled' where id = $1",
                        ids["trip"],
                    )
                    await asyncio.sleep(0.05)
                    return "cancelled"
            finally:
                await connection.close()

        outcomes = await asyncio.gather(create_booking(), cancel_trip())
        final = await admin.fetchrow(
            """
            select t.status::text as trip_status,
                   (count(b.id) filter (where b.status = 'pending'))::int as pending_bookings
            from public.bus_trips t
            left join public.bookings b on b.trip_id = t.id
            where t.id = $1
            group by t.id
            """,
            ids["trip"],
        )
        assert sorted(outcomes) in (["blocked", "created"], ["cancelled", "unavailable"])
        if final["trip_status"] == "cancelled":
            assert final["pending_bookings"] == 0
        else:
            assert final["trip_status"] == "scheduled"
            assert final["pending_bookings"] == 1
    finally:
        if ids:
            await _cleanup_case(admin, ids, with_booking=False)
        await admin.close()
