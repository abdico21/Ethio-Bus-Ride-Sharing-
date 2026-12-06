-- Ethio Bus payment foundation — migration 0004
-- Target: dedicated Ethio Bus Supabase project only.
-- Safe to review before applying. No payment provider is enabled by this migration.

begin;

-- One client retry key per payer prevents duplicate payment-attempt creation.
alter table public.payments
  add column if not exists idempotency_key text,
  add column if not exists checkout_url text,
  add column if not exists expires_at timestamptz,
  add column if not exists updated_at timestamptz not null default now();

-- Existing historical rows may have NULL idempotency_key. New API-created rows
-- must always provide a key; this partial unique index preserves old rows.
create unique index if not exists payments_payer_idempotency_key_uidx
  on public.payments (payer_user_id, idempotency_key)
  where idempotency_key is not null;

-- Prevent two simultaneously chargeable attempts for the same booking. Stop with a
-- clear error if historical data already contains duplicates; reconcile those rows
-- manually rather than deleting or silently changing payment records.
do $$
begin
  if exists (
    select 1
    from public.payments
    where status::text in ('initiated', 'pending')
    group by booking_id
    having count(*) > 1
  ) then
    raise exception 'Duplicate open payment attempts exist; reconcile them before applying migration 0004';
  end if;
end $$;

create unique index if not exists payments_one_open_attempt_per_booking_uidx
  on public.payments (booking_id)
  where status in ('initiated', 'pending');

-- Provider callbacks are recorded once by provider + event identifier.
-- Payload body is deliberately not stored; retain only a digest and safe metadata.
create table if not exists public.payment_webhook_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (length(provider) between 2 and 40),
  provider_event_id text not null check (length(provider_event_id) between 1 and 200),
  provider_reference text,
  event_type text not null check (length(event_type) between 1 and 100),
  payload_sha256 text not null check (payload_sha256 ~ '^[a-f0-9]{64}$'),
  processing_status text not null default 'received'
    check (processing_status in ('received', 'processed', 'ignored', 'failed')),
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  failure_code text,
  unique (provider, provider_event_id)
);

-- Webhook records are backend-only. Do not grant direct client access.
alter table public.payment_webhook_events enable row level security;
revoke all on table public.payment_webhook_events from anon, authenticated;
revoke all on table public.payment_webhook_events from public;

-- Payments remain backend-written; this patch does not widen client permissions.
revoke insert, update, delete on table public.payments from anon, authenticated;

commit;
