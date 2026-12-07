-- Staging-safe operator application workflow.
create table if not exists public.operator_applications (
  id uuid primary key default gen_random_uuid(),
  applicant_user_id uuid not null references public.profiles(id) on delete cascade,
  legal_name text not null check (char_length(trim(legal_name)) between 2 and 200),
  display_name text not null check (char_length(trim(display_name)) between 2 and 120),
  registration_number text,
  contact_phone text not null check (char_length(trim(contact_phone)) between 7 and 30),
  contact_email text not null check (char_length(trim(contact_email)) between 5 and 254),
  notes text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (applicant_user_id)
);
create index if not exists operator_applications_status_created_idx
  on public.operator_applications(status, created_at desc);
alter table public.operator_applications enable row level security;
revoke all on public.operator_applications from anon, authenticated;
