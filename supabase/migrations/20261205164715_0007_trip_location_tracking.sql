-- Live trip GPS. Only the trusted API server writes/reads this table.
-- Do not expose driver coordinates directly through the Supabase client.
create table public.trip_location_updates (
    id uuid primary key default gen_random_uuid(),
    trip_id uuid not null references public.bus_trips(id) on delete cascade,
    driver_user_id uuid not null references public.profiles(id),
    latitude double precision not null check (latitude between -90 and 90),
    longitude double precision not null check (longitude between -180 and 180),
    accuracy_m double precision check (accuracy_m is null or accuracy_m between 0 and 10000),
    speed_mps double precision check (speed_mps is null or speed_mps between 0 and 150),
    bearing_degrees double precision check (bearing_degrees is null or bearing_degrees >= 0 and bearing_degrees < 360),
    captured_at timestamptz not null,
    recorded_at timestamptz not null default now()
);

create index trip_location_latest_idx
    on public.trip_location_updates (trip_id, captured_at desc);
create index trip_location_driver_idx
    on public.trip_location_updates (driver_user_id, recorded_at desc);

alter table public.trip_location_updates enable row level security;
revoke all on public.trip_location_updates from anon, authenticated;
