-- User-owned device registrations and durable in-app notification inbox.
create table public.notification_devices (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id) on delete cascade,
    fcm_token text not null unique,
    platform text not null check (platform in ('android', 'ios', 'web')),
    device_label text,
    last_seen_at timestamptz not null default now(),
    created_at timestamptz not null default now()
);
create index if not exists notification_devices_user_idx on public.notification_devices(user_id);

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id) on delete cascade,
    notification_type text not null,
    title text not null,
    body text not null,
    data jsonb not null default '{}'::jsonb,
    read_at timestamptz,
    created_at timestamptz not null default now()
);
create index if not exists notifications_user_created_idx on public.notifications(user_id, created_at desc);
create index if not exists notifications_unread_idx on public.notifications(user_id) where read_at is null;

alter table public.notification_devices enable row level security;
alter table public.notifications enable row level security;
revoke all on public.notification_devices, public.notifications from anon, authenticated;
-- All access is through the authenticated FastAPI server; deny-by-default client RLS.
