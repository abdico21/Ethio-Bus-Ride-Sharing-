-- Give manual bank-transfer review a bounded reservation window.
-- Existing submissions inherit a 24-hour expiry from their creation time.
begin;

alter table public.bank_transfer_submissions
  add column if not exists expires_at timestamptz;

update public.bank_transfer_submissions
set expires_at = created_at + interval '24 hours'
where expires_at is null;

alter table public.bank_transfer_submissions
  alter column expires_at set default (now() + interval '24 hours'),
  alter column expires_at set not null;

update public.payments p
set expires_at = s.expires_at,
    updated_at = now()
from public.bank_transfer_submissions s
where s.payment_id = p.id
  and p.provider = 'bank_transfer'
  and p.expires_at is null;

create index if not exists idx_bank_transfer_submissions_pending_expiry
  on public.bank_transfer_submissions (expires_at)
  where status = 'pending';

commit;
