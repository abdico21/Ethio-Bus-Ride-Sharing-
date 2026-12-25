-- Wallet bank-transfer deposits for the staging wallet workflow.
-- Uses a system clearing account so every posted journal balances.
-- Apply only to the dedicated staging database after review.

begin;

alter table public.wallet_accounts
  add column if not exists account_type text not null default 'customer';

alter table public.wallet_accounts
  alter column user_id drop not null;

alter table public.wallet_accounts
  add constraint wallet_accounts_account_type_check
  check (account_type in ('customer', 'system'));

alter table public.wallet_accounts
  add constraint wallet_accounts_owner_type_check
  check (
    (account_type = 'customer' and user_id is not null)
    or (account_type = 'system' and user_id is null)
  );

create unique index if not exists wallet_accounts_customer_currency_uidx
  on public.wallet_accounts(user_id, currency)
  where account_type = 'customer';

create unique index if not exists wallet_accounts_system_currency_uidx
  on public.wallet_accounts(currency)
  where account_type = 'system';

drop policy if exists wallet_accounts_read_own on public.wallet_accounts;
create policy wallet_accounts_read_own on public.wallet_accounts
for select to authenticated
using (account_type = 'customer' and user_id = (select auth.uid()));

create table if not exists public.wallet_deposit_requests (
  id uuid primary key default gen_random_uuid(),
  passenger_user_id uuid not null references public.profiles(id),
  sender_bank_name text not null check (char_length(trim(sender_bank_name)) between 2 and 100),
  sender_name text not null check (char_length(trim(sender_name)) between 2 and 120),
  sender_account_last4 char(4) not null check (sender_account_last4 ~ '^[0-9]{4}$'),
  transfer_reference text not null check (char_length(trim(transfer_reference)) between 6 and 100),
  amount_minor bigint not null check (amount_minor > 0),
  currency char(3) not null default 'ETB' check (currency = 'ETB'),
  proof_object_path text,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (proof_object_path is null or char_length(proof_object_path) between 1 and 500),
  check (
    (status = 'pending' and reviewed_by is null and reviewed_at is null)
    or (status in ('approved', 'rejected') and reviewed_by is not null and reviewed_at is not null)
  )
);

create unique index if not exists wallet_deposit_bank_reference_uidx
  on public.wallet_deposit_requests (lower(sender_bank_name), lower(transfer_reference));

create index if not exists wallet_deposit_passenger_created_idx
  on public.wallet_deposit_requests(passenger_user_id, created_at desc);

create index if not exists wallet_deposit_review_queue_idx
  on public.wallet_deposit_requests(status, created_at)
  where status = 'pending';

alter table public.wallet_deposit_requests enable row level security;
revoke all on public.wallet_deposit_requests from public, anon, authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wallet-deposit-proofs',
  'wallet-deposit-proofs',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']::text[]
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create or replace function private.can_access_wallet_deposit_proof(
  p_object_name text,
  p_action text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    (select auth.uid()) is not null
    and p_action in ('upload', 'read')
    and exists (
      select 1
      from public.wallet_deposit_requests d
      where d.passenger_user_id::text = (storage.foldername(p_object_name))[1]
        and d.id::text = (storage.foldername(p_object_name))[2]
        and (
          (p_action = 'upload' and d.passenger_user_id = (select auth.uid()) and d.status = 'pending')
          or
          (p_action = 'read' and (
            d.passenger_user_id = (select auth.uid())
            or exists (
              select 1 from public.user_roles ur
              where ur.user_id = (select auth.uid()) and ur.role = 'admin'
            )
            or exists (
              select 1 from public.user_roles ur
              where ur.user_id = (select auth.uid()) and ur.role = 'operator'
            )
            or exists (
              select 1 from public.operators op
              where op.owner_user_id = (select auth.uid())
            )
          ))
        )
    );
$function$;

revoke all on function private.can_access_wallet_deposit_proof(text, text) from public, anon, authenticated;
grant execute on function private.can_access_wallet_deposit_proof(text, text) to authenticated;

drop policy if exists wallet_deposit_proof_insert on storage.objects;
create policy wallet_deposit_proof_insert
on storage.objects for insert to authenticated
with check (
  bucket_id = 'wallet-deposit-proofs'
  and private.can_access_wallet_deposit_proof(name, 'upload')
);

drop policy if exists wallet_deposit_proof_select on storage.objects;
create policy wallet_deposit_proof_select
on storage.objects for select to authenticated
using (
  bucket_id = 'wallet-deposit-proofs'
  and private.can_access_wallet_deposit_proof(name, 'read')
);

commit;
