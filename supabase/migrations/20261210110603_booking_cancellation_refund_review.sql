create table if not exists public.booking_cancellation_requests (
    id uuid primary key default gen_random_uuid(),
    booking_id uuid not null references public.bookings(id) on delete restrict,
    payment_id uuid not null references public.payments(id) on delete restrict,
    passenger_user_id uuid not null,
    reason text not null check (char_length(trim(reason)) between 3 and 1000),
    status text not null default 'requested'
        check (status in ('requested', 'approved', 'rejected', 'completed')),
    refund_amount_minor bigint not null check (refund_amount_minor > 0),
    currency char(3) not null,
    admin_note text,
    refund_reference text,
    requested_at timestamptz not null default now(),
    reviewed_at timestamptz,
    reviewed_by uuid,
    completed_at timestamptz,
    constraint booking_cancellation_refund_reference_required
        check (status <> 'completed' or (refund_reference is not null and completed_at is not null))
);

create unique index if not exists booking_cancellation_one_active_request
    on public.booking_cancellation_requests (booking_id)
    where status in ('requested', 'approved', 'completed');

create index if not exists booking_cancellation_review_queue
    on public.booking_cancellation_requests (status, requested_at desc);

create index if not exists booking_cancellation_passenger_history
    on public.booking_cancellation_requests (passenger_user_id, requested_at desc);

alter table public.booking_cancellation_requests enable row level security;
revoke all on public.booking_cancellation_requests from anon, authenticated;
