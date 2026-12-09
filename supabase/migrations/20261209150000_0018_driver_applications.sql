-- Staging-safe driver application and admin approval workflow.
-- Driver roles are never self-assigned; approval is the only application path.
create table if not exists public.driver_applications (
  id uuid primary key default gen_random_uuid(),
  applicant_user_id uuid not null references public.profiles(id) on delete cascade,
  license_number text not null check (char_length(trim(license_number)) between 3 and 80),
  license_class text not null check (char_length(trim(license_class)) between 1 and 30),
  license_expiry_date date not null,
  experience_years integer not null check (experience_years between 0 and 60),
  contact_phone text not null check (char_length(trim(contact_phone)) between 7 and 30),
  notes text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (applicant_user_id)
);
create unique index if not exists driver_applications_license_number_ci_idx
  on public.driver_applications (lower(trim(license_number)));
create index if not exists driver_applications_status_created_idx
  on public.driver_applications(status, created_at desc);
alter table public.driver_applications enable row level security;
revoke all on public.driver_applications from anon, authenticated;
