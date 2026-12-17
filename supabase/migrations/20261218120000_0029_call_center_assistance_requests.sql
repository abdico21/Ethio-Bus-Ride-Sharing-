-- Call-center assisted booking requests. Apply only to the dedicated staging project.
create table if not exists public.call_center_staff (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    granted_by uuid not null references public.profiles(id),
    granted_at timestamptz not null default now()
);

create table if not exists public.call_center_requests (
    id uuid primary key default gen_random_uuid(),
    passenger_user_id uuid not null references public.profiles(id) on delete restrict,
    trip_id uuid references public.bus_trips(id) on delete restrict,
    request_note text not null check (char_length(trim(request_note)) between 3 and 1000),
    consented_at timestamptz not null,
    status text not null default 'requested'
        check (status in ('requested','assigned','in_progress','completed','cancelled')),
    assigned_to uuid references public.profiles(id) on delete restrict,
    staff_note text check (staff_note is null or char_length(staff_note) <= 1000),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    completed_at timestamptz,
    check ((status in ('assigned','in_progress') and assigned_to is not null)
        or status not in ('assigned','in_progress'))
);

create index if not exists call_center_request_queue
    on public.call_center_requests(status, created_at asc);
create index if not exists call_center_request_passenger_history
    on public.call_center_requests(passenger_user_id, created_at desc);
create index if not exists call_center_request_assignee
    on public.call_center_requests(assigned_to, status, created_at asc);

alter table public.call_center_staff enable row level security;
alter table public.call_center_requests enable row level security;
revoke all on public.call_center_staff from anon, authenticated;
revoke all on public.call_center_requests from anon, authenticated;

create table if not exists public.call_center_audit_events (
    id uuid primary key default gen_random_uuid(),
    actor_user_id uuid not null references public.profiles(id) on delete restrict,
    request_id uuid references public.call_center_requests(id) on delete restrict,
    target_user_id uuid references public.profiles(id) on delete restrict,
    action text not null check (action in ('request_updated','staff_granted','staff_revoked')),
    old_status text,
    new_status text,
    created_at timestamptz not null default now()
);
create index if not exists call_center_audit_request_history
    on public.call_center_audit_events(request_id, created_at desc);
alter table public.call_center_audit_events enable row level security;
revoke all on public.call_center_audit_events from anon, authenticated;

-- Persist the assisted booking link and make retries safe across API restarts.
alter table public.call_center_requests
    add column if not exists booking_id uuid unique references public.bookings(id) on delete restrict,
    add column if not exists booking_idempotency_key text;

alter table public.call_center_requests
    drop constraint if exists call_center_requests_status_check;

alter table public.call_center_requests
    add constraint call_center_requests_status_check
    check (status in ('requested','assigned','in_progress','booking_in_progress','booking_created','completed','cancelled'));

create index if not exists call_center_request_booking
    on public.call_center_requests(booking_id) where booking_id is not null;

alter table public.call_center_requests
    add column if not exists booking_seat_id uuid references public.trip_seats(id) on delete restrict;

-- Contact consent and permission to place a temporary seat hold are distinct.
alter table public.call_center_requests
    add column if not exists booking_consented_at timestamptz;

alter table public.call_center_audit_events
    drop constraint if exists call_center_audit_events_action_check;
alter table public.call_center_audit_events
    add constraint call_center_audit_events_action_check
    check (action in ('request_created','request_updated','staff_granted','staff_revoked'));

alter table public.call_center_requests
    add constraint call_center_trip_requires_booking_consent
    check (trip_id is null or booking_consented_at is not null);
