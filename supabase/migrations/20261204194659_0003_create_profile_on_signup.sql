-- Create a default passenger profile and role for each new Supabase Auth user.
create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare profile_name text;
begin
 profile_name := coalesce(
   nullif(new.raw_user_meta_data ->> 'full_name', ''),
   nullif(split_part(coalesce(new.email, new.phone, ''), '@', 1), ''),
   'Passenger'
 );
 insert into public.profiles (id, full_name) values (new.id, profile_name)
 on conflict (id) do nothing;
 insert into public.user_roles (user_id, role)
 values (new.id, 'passenger'::public.account_role)
 on conflict (user_id, role) do nothing;
 return new;
end; $$;
revoke all on function public.handle_new_auth_user() from public, anon, authenticated;
create trigger on_auth_user_created_profile after insert on auth.users
for each row execute function public.handle_new_auth_user();
