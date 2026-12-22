-- Admin-assisted phone verification. Phone ownership is not asserted by signup.
alter table public.profiles
  add column if not exists phone_verified boolean not null default false,
  add column if not exists phone_verified_at timestamptz,
  add column if not exists phone_verified_by uuid references public.profiles(id) on delete set null,
  add column if not exists phone_verification_note text;

alter table public.profiles
  add constraint profiles_phone_verification_consistent
  check (
    (phone_verified = false and phone_verified_at is null and phone_verified_by is null)
    or
    (phone_verified = true and phone_verified_at is not null and phone_verified_by is not null)
  );

create table if not exists public.phone_verification_audit (
  id uuid primary key default gen_random_uuid(),
  subject_user_id uuid not null references public.profiles(id) on delete cascade,
  actor_user_id uuid not null references public.profiles(id),
  action text not null check (action in ('verified', 'revoked')),
  note text not null check (char_length(note) between 8 and 500),
  created_at timestamptz not null default now()
);

create index if not exists phone_verification_audit_subject_created_idx
  on public.phone_verification_audit(subject_user_id, created_at desc);

alter table public.phone_verification_audit enable row level security;
revoke all on table public.phone_verification_audit from public, anon, authenticated;
