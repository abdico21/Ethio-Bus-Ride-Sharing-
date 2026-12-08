-- Staging-only bank transfer reconciliation workflow.
-- Passenger submission remains disabled until receiving-account details and
-- the operator verification procedure have been configured on the API host.

begin;

create table if not exists public.bank_transfer_submissions (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references public.payments(id),
  booking_id uuid not null references public.bookings(id),
  payer_user_id uuid not null references public.profiles(id),
  operator_id uuid not null references public.operators(id),
  transfer_reference text not null check (char_length(trim(transfer_reference)) between 6 and 100),
  sender_name text not null check (char_length(trim(sender_name)) between 2 and 120),
  sender_account_last4 char(4) not null check (sender_account_last4 ~ '^[0-9]{4}$'),
  declared_amount_minor bigint not null check (declared_amount_minor > 0),
  currency char(3) not null default 'ETB',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (operator_id, transfer_reference)
);

create index if not exists bank_transfer_submissions_operator_status_created_idx
  on public.bank_transfer_submissions(operator_id, status, created_at desc);
create index if not exists bank_transfer_submissions_payer_created_idx
  on public.bank_transfer_submissions(payer_user_id, created_at desc);

alter table public.bank_transfer_submissions enable row level security;
revoke all on public.bank_transfer_submissions from public, anon, authenticated;

commit;
