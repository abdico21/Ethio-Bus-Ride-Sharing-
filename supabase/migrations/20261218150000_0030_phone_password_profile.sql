-- Store the unverified phone identifier on profiles for phone/password accounts.
-- This does not enable Supabase Phone Auth and does not send SMS.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    profile_name text;
    profile_phone text;
begin
    profile_name := coalesce(
        nullif(new.raw_user_meta_data ->> 'full_name', ''),
        nullif(split_part(coalesce(new.email, new.phone, ''), '@', 1), ''),
        'Passenger'
    );
    profile_phone := nullif(new.raw_user_meta_data ->> 'phone_e164', '');

    insert into public.profiles (id, full_name, phone_e164)
    values (new.id, profile_name, profile_phone)
    on conflict (id) do update
      set phone_e164 = coalesce(public.profiles.phone_e164, excluded.phone_e164);

    insert into public.user_roles (user_id, role)
    values (new.id, 'passenger'::public.account_role)
    on conflict (user_id, role) do nothing;

    return new;
end;
$$;

revoke all on function public.handle_new_auth_user() from public, anon, authenticated;

-- Store only HMAC fingerprints of client IPs, never raw IP addresses.
create table if not exists public.phone_auth_rate_limits (
    key_hash text not null,
    action text not null check (action in ('signup', 'login')),
    window_started_at timestamptz not null default now(),
    attempt_count integer not null default 1 check (attempt_count > 0),
    primary key (key_hash, action)
);

alter table public.phone_auth_rate_limits enable row level security;
revoke all on table public.phone_auth_rate_limits from public, anon, authenticated;

create or replace function public.consume_phone_auth_rate_limit(
    p_key_hash text,
    p_action text,
    p_limit integer,
    p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    current_count integer;
begin
    if p_action not in ('signup', 'login')
       or p_limit < 1
       or p_window_seconds < 1
       or length(p_key_hash) < 32 then
        return false;
    end if;

    delete from public.phone_auth_rate_limits
    where window_started_at < now() - interval '1 day';

    insert into public.phone_auth_rate_limits (key_hash, action, window_started_at, attempt_count)
    values (p_key_hash, p_action, now(), 1)
    on conflict (key_hash, action) do update
      set attempt_count = case
            when public.phone_auth_rate_limits.window_started_at
                 < now() - pg_catalog.make_interval(secs => p_window_seconds)
            then 1
            else public.phone_auth_rate_limits.attempt_count + 1
          end,
          window_started_at = case
            when public.phone_auth_rate_limits.window_started_at
                 < now() - pg_catalog.make_interval(secs => p_window_seconds)
            then now()
            else public.phone_auth_rate_limits.window_started_at
          end
    returning attempt_count into current_count;

    return current_count <= p_limit;
end;
$$;

revoke all on function public.consume_phone_auth_rate_limit(text, text, integer, integer) from public, anon, authenticated;
grant execute on function public.consume_phone_auth_rate_limit(text, text, integer, integer) to service_role;
