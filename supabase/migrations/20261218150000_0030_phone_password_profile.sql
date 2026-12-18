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
