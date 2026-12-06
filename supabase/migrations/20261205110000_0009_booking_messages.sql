-- Secure passenger/assigned-driver messages scoped to a confirmed booking.
create table if not exists public.booking_messages (
    id uuid primary key default gen_random_uuid(),
    booking_id uuid not null references public.bookings(id) on delete cascade,
    sender_user_id uuid not null references public.profiles(id) on delete cascade,
    body text not null check (char_length(btrim(body)) between 1 and 2000),
    created_at timestamptz not null default now(),
    read_at timestamptz
);

create index if not exists booking_messages_thread_created_idx
    on public.booking_messages (booking_id, created_at desc);
create index if not exists booking_messages_sender_created_idx
    on public.booking_messages (sender_user_id, created_at desc);

alter table public.booking_messages enable row level security;
-- All reads/writes go through the authenticated FastAPI service, which checks
-- the passenger booking owner or the trip's assigned driver on every request.
revoke all on public.booking_messages from anon, authenticated;
