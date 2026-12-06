
-- Ethio Bus Ride-Sharing: foundational schema
-- Apply only to a dedicated development/staging Supabase project after review.
-- All timestamps are stored as timestamptz (UTC).

create extension if not exists pgcrypto;

create type public.account_role as enum ('passenger', 'driver', 'operator', 'admin');
create type public.account_status as enum ('pending', 'active', 'suspended', 'rejected');
create type public.vehicle_status as enum ('pending', 'verified', 'rejected', 'inactive');
create type public.trip_status as enum ('draft', 'scheduled', 'boarding', 'in_progress', 'completed', 'cancelled');
create type public.booking_status as enum ('pending', 'confirmed', 'cancelled', 'completed', 'refunded');
create type public.payment_status as enum ('initiated', 'pending', 'succeeded', 'failed', 'refunded');

create table public.profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    full_name text not null,
    phone_e164 text unique,
    preferred_language text not null default 'en',
    status public.account_status not null default 'pending',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create table public.user_roles (
    user_id uuid not null references public.profiles(id) on delete cascade,
    role public.account_role not null,
    created_at timestamptz not null default now(),
    primary key (user_id, role)
);

create table public.operators (
    id uuid primary key default gen_random_uuid(),
    owner_user_id uuid not null references public.profiles(id),
    legal_name text not null,
    display_name text not null,
    registration_number text,
    status public.account_status not null default 'pending',
    created_at timestamptz not null default now(),
    unique (owner_user_id, legal_name)
);

create table public.vehicles (
    id uuid primary key default gen_random_uuid(),
    operator_id uuid references public.operators(id),
    owner_user_id uuid not null references public.profiles(id),
    plate_number text not null unique,
    vehicle_type text not null,
    seat_capacity integer not null check (seat_capacity > 0),
    status public.vehicle_status not null default 'pending',
    created_at timestamptz not null default now()
);

create table public.cities (
    id bigint generated always as identity primary key,
    name text not null,
    region text,
    country_code char(2) not null default 'ET',
    unique (name, region, country_code)
);

create table public.stations (
    id uuid primary key default gen_random_uuid(),
    city_id bigint not null references public.cities(id),
    name text not null,
    address text,
    latitude double precision,
    longitude double precision,
    created_at timestamptz not null default now(),
    check (latitude is null or latitude between -90 and 90),
    check (longitude is null or longitude between -180 and 180)
);

create table public.routes (
    id uuid primary key default gen_random_uuid(),
    operator_id uuid references public.operators(id),
    origin_station_id uuid not null references public.stations(id),
    destination_station_id uuid not null references public.stations(id),
    distance_km numeric(9,2),
    active boolean not null default true,
    created_at timestamptz not null default now(),
    check (origin_station_id <> destination_station_id),
    check (distance_km is null or distance_km > 0)
);

create table public.bus_trips (
    id uuid primary key default gen_random_uuid(),
    route_id uuid not null references public.routes(id),
    vehicle_id uuid not null references public.vehicles(id),
    driver_user_id uuid not null references public.profiles(id),
    departure_at timestamptz not null,
    arrival_estimate_at timestamptz,
    fare_minor bigint not null check (fare_minor >= 0),
    currency char(3) not null default 'ETB',
    status public.trip_status not null default 'scheduled',
    created_at timestamptz not null default now(),
    check (arrival_estimate_at is null or arrival_estimate_at > departure_at)
);

create table public.trip_seats (
    id uuid primary key default gen_random_uuid(),
    trip_id uuid not null references public.bus_trips(id) on delete cascade,
    seat_code text not null,
    active boolean not null default true,
    unique (trip_id, seat_code),
    unique (id, trip_id)
);

create table public.bookings (
    id uuid primary key default gen_random_uuid(),
    passenger_user_id uuid not null references public.profiles(id),
    trip_id uuid references public.bus_trips(id),
    seat_id uuid,
    status public.booking_status not null default 'pending',
    amount_minor bigint not null check (amount_minor >= 0),
    currency char(3) not null default 'ETB',
    idempotency_key text not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    unique (passenger_user_id, idempotency_key),
    foreign key (seat_id, trip_id) references public.trip_seats(id, trip_id),
    check ((trip_id is null) = (seat_id is null))
);

-- A seat can have at most one live reservation/confirmed booking per trip.
create unique index one_live_booking_per_seat
on public.bookings (trip_id, seat_id)
where status in ('pending', 'confirmed');

create table public.payments (
    id uuid primary key default gen_random_uuid(),
    booking_id uuid not null references public.bookings(id),
    payer_user_id uuid not null references public.profiles(id),
    provider text not null,
    provider_reference text,
    status public.payment_status not null default 'initiated',
    amount_minor bigint not null check (amount_minor >= 0),
    currency char(3) not null default 'ETB',
    created_at timestamptz not null default now(),
    unique (provider, provider_reference)
);

create table public.tickets (
    id uuid primary key default gen_random_uuid(),
    booking_id uuid not null unique references public.bookings(id),
    public_ticket_code text not null unique,
    qr_payload_version integer not null default 1,
    qr_payload text not null,
    issued_at timestamptz not null default now(),
    revoked_at timestamptz
);

create table public.ticket_scans (
    id uuid primary key default gen_random_uuid(),
    ticket_id uuid not null references public.tickets(id),
    scanned_by uuid not null references public.profiles(id),
    scanned_at timestamptz not null default now(),
    result text not null check (result in ('accepted', 'duplicate', 'rejected')),
    device_id text
);

create table public.audit_logs (
    id bigint generated always as identity primary key,
    actor_user_id uuid references public.profiles(id),
    action text not null,
    resource_type text not null,
    resource_id text,
    metadata jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
);

create index bookings_passenger_created_idx on public.bookings(passenger_user_id, created_at desc);
create index trips_departure_status_idx on public.bus_trips(departure_at, status);
create index payments_booking_idx on public.payments(booking_id, created_at desc);
create index stations_city_idx on public.stations(city_id);

-- RLS is enabled on every exposed application table.
alter table public.profiles enable row level security;
alter table public.user_roles enable row level security;
alter table public.operators enable row level security;
alter table public.vehicles enable row level security;
alter table public.cities enable row level security;
alter table public.stations enable row level security;
alter table public.routes enable row level security;
alter table public.bus_trips enable row level security;
alter table public.trip_seats enable row level security;
alter table public.bookings enable row level security;
alter table public.payments enable row level security;
alter table public.tickets enable row level security;
alter table public.ticket_scans enable row level security;
alter table public.audit_logs enable row level security;

-- Users can read/update their own profile; role assignment is server/admin-only.
create policy "profile_select_own" on public.profiles
for select to authenticated using ((select auth.uid()) = id);
create policy "profile_update_own" on public.profiles
for update to authenticated using ((select auth.uid()) = id)
with check ((select auth.uid()) = id);

create policy "roles_select_own" on public.user_roles
for select to authenticated using ((select auth.uid()) = user_id);

-- Public reference data is readable by signed-in users; writes are server/admin-only.
create policy "cities_read_authenticated" on public.cities
for select to authenticated using (true);
create policy "stations_read_authenticated" on public.stations
for select to authenticated using (true);
create policy "routes_read_authenticated" on public.routes
for select to authenticated using (active = true);
create policy "trips_read_authenticated" on public.bus_trips
for select to authenticated using (status in ('scheduled', 'boarding', 'in_progress', 'completed'));
create policy "trip_seats_read_authenticated" on public.trip_seats
for select to authenticated using (
    exists (
        select 1 from public.bus_trips t
        where t.id = trip_id and t.status in ('scheduled', 'boarding')
    )
);

create policy "operators_read_active" on public.operators
for select to authenticated using (status = 'active');

create policy "vehicles_read_verified" on public.vehicles
for select to authenticated using (status = 'verified');

create policy "bookings_read_own" on public.bookings
for select to authenticated using ((select auth.uid()) = passenger_user_id);

create policy "payments_read_own" on public.payments
for select to authenticated using ((select auth.uid()) = payer_user_id);

create policy "tickets_read_booking_owner" on public.tickets
for select to authenticated using (
    exists (
        select 1 from public.bookings b
        where b.id = booking_id and b.passenger_user_id = (select auth.uid())
    )
);

-- Ticket scans and audit logs are not directly readable by ordinary users.
-- Writes to bookings, payments, tickets, and role assignments must go through
-- trusted backend operations; no client INSERT/UPDATE policies are defined here.


-- Additional ride-sharing, wallet, and notification foundations.
create type public.ride_status as enum ('draft', 'published', 'matched', 'in_progress', 'completed', 'cancelled');

create table public.shared_rides (
    id uuid primary key default gen_random_uuid(),
    driver_user_id uuid not null references public.profiles(id),
    vehicle_id uuid not null references public.vehicles(id),
    origin_label text not null,
    destination_label text not null,
    origin_latitude double precision,
    origin_longitude double precision,
    destination_latitude double precision,
    destination_longitude double precision,
    departure_at timestamptz not null,
    available_seats integer not null check (available_seats > 0),
    fare_per_seat_minor bigint not null check (fare_per_seat_minor >= 0),
    currency char(3) not null default 'ETB',
    status public.ride_status not null default 'draft',
    created_at timestamptz not null default now(),
    check (origin_latitude is null or origin_latitude between -90 and 90),
    check (origin_longitude is null or origin_longitude between -180 and 180),
    check (destination_latitude is null or destination_latitude between -90 and 90),
    check (destination_longitude is null or destination_longitude between -180 and 180)
);

create table public.ride_requests (
    id uuid primary key default gen_random_uuid(),
    ride_id uuid not null references public.shared_rides(id),
    passenger_user_id uuid not null references public.profiles(id),
    seats_requested integer not null check (seats_requested > 0),
    status text not null check (status in ('requested', 'accepted', 'rejected', 'cancelled', 'completed')),
    pickup_label text not null,
    dropoff_label text not null,
    idempotency_key text not null,
    created_at timestamptz not null default now(),
    unique (passenger_user_id, idempotency_key)
);

create table public.wallet_accounts (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    currency char(3) not null default 'ETB',
    created_at timestamptz not null default now(),
    unique (user_id, currency)
);

-- Immutable double-entry ledger. Each journal transaction must balance per currency.
create table public.wallet_journals (
    id uuid primary key default gen_random_uuid(),
    reference_type text not null,
    reference_id text not null,
    idempotency_key text not null unique,
    created_at timestamptz not null default now()
);

create table public.wallet_entries (
    id uuid primary key default gen_random_uuid(),
    journal_id uuid not null references public.wallet_journals(id),
    wallet_account_id uuid not null references public.wallet_accounts(id),
    direction text not null check (direction in ('debit', 'credit')),
    amount_minor bigint not null check (amount_minor > 0),
    currency char(3) not null default 'ETB',
    created_at timestamptz not null default now()
);

create table public.notifications (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    title text not null,
    body text not null,
    notification_type text not null,
    data jsonb not null default '{}'::jsonb,
    read_at timestamptz,
    created_at timestamptz not null default now()
);

create table public.device_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id),
    token text not null unique,
    platform text not null check (platform in ('android', 'ios', 'web')),
    last_seen_at timestamptz not null default now(),
    disabled_at timestamptz
);

alter table public.shared_rides enable row level security;
alter table public.ride_requests enable row level security;
alter table public.wallet_accounts enable row level security;
alter table public.wallet_journals enable row level security;
alter table public.wallet_entries enable row level security;
alter table public.notifications enable row level security;
alter table public.device_tokens enable row level security;

create policy "published_rides_read_authenticated" on public.shared_rides
for select to authenticated
using (status in ('published', 'matched', 'in_progress'));

create policy "ride_requests_read_participants" on public.ride_requests
for select to authenticated
using (
    passenger_user_id = (select auth.uid())
    or exists (
        select 1 from public.shared_rides r
        where r.id = ride_id and r.driver_user_id = (select auth.uid())
    )
);

create policy "wallet_accounts_read_own" on public.wallet_accounts
for select to authenticated
using (user_id = (select auth.uid()));

create policy "wallet_entries_read_own" on public.wallet_entries
for select to authenticated
using (
    exists (
        select 1 from public.wallet_accounts a
        where a.id = wallet_account_id and a.user_id = (select auth.uid())
    )
);

create policy "notifications_read_own" on public.notifications
for select to authenticated
using (user_id = (select auth.uid()));

create policy "notifications_update_own" on public.notifications
for update to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create policy "device_tokens_manage_own" on public.device_tokens
for all to authenticated
using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

create index shared_rides_departure_status_idx on public.shared_rides(departure_at, status);
create index ride_requests_ride_status_idx on public.ride_requests(ride_id, status);
create index wallet_entries_account_created_idx on public.wallet_entries(wallet_account_id, created_at desc);
create index notifications_user_created_idx on public.notifications(user_id, created_at desc);
create index device_tokens_user_idx on public.device_tokens(user_id) where disabled_at is null;

-- Financial and booking mutations are deliberately not granted to mobile clients.
-- Implement them as authenticated FastAPI service operations with transactions,
-- idempotency keys, ownership checks, and verified payment-provider callbacks.
-- Wallet journals/entries must be append-only; grant no direct client write policies.

-- Security hardening applied to the dedicated Supabase project.
-- Profiles: authenticated users may edit only non-privileged profile fields.
revoke update on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (full_name, phone_e164, preferred_language) on public.profiles to authenticated;

-- Privileged mutations are performed by the trusted FastAPI service only.
revoke all on public.user_roles, public.operators, public.vehicles, public.bus_trips,
 public.trip_seats, public.bookings, public.payments, public.tickets, public.ticket_scans,
 public.audit_logs, public.ride_requests, public.wallet_accounts, public.wallet_journals,
 public.wallet_entries from anon, authenticated;

-- Wallet journals and entries are append-only.
create function public.reject_wallet_mutation() returns trigger
language plpgsql set search_path = ''
as $$ begin raise exception 'Wallet ledger records are immutable'; end; $$;
create trigger wallet_journals_immutable before update or delete on public.wallet_journals
 for each row execute function public.reject_wallet_mutation();
create trigger wallet_entries_immutable before update or delete on public.wallet_entries
 for each row execute function public.reject_wallet_mutation();
