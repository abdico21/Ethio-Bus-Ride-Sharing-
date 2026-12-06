# Initial administrator bootstrap (staging first)

This is a one-time, owner-operated procedure for a dedicated staging Supabase
project. It does not create an admin through public signup or an application
endpoint. Never run it against production as part of staging validation.

## Preconditions

1. Confirm the Supabase dashboard project is the staging project
   `dsfgquxloatkaewcrobl` (Ethio Bus Ride-Sharing), not production.
2. The intended administrator has already signed up through the staging app
   and completed email confirmation.
3. Verify the person's identity through an independent, trusted channel.
   An email address alone is not proof of identity.
4. Sign in to the staging Supabase SQL Editor as the project owner.
5. Replace the placeholder email below with the verified staging account email.
   Do not paste passwords, access tokens, service-role keys, or database
   credentials into chat or source control.

## One-time SQL

Run this only after all preconditions are satisfied. The block aborts if the
email does not identify exactly one confirmed Auth user, if that user has no
profile, or if an administrator already exists. It does not print credentials.

```sql
begin;

do $bootstrap$
declare
  target_email text := 'REPLACE-WITH-VERIFIED-STAGING-EMAIL';
  target_user_id uuid;
  admin_count integer;
begin
  if target_email = 'REPLACE-WITH-VERIFIED-STAGING-EMAIL'
     or position('@' in target_email) < 2 then
    raise exception 'Set target_email to the independently verified staging account email';
  end if;

  select count(*) into admin_count
  from public.user_roles
  where role = 'admin';

  if admin_count <> 0 then
    raise exception 'An admin role already exists; use the normal admin approval process';
  end if;

  select id into target_user_id
  from auth.users
  where lower(email) = lower(target_email)
    and email_confirmed_at is not null;

  if target_user_id is null then
    raise exception 'No confirmed Auth user found for that email';
  end if;

  if (select count(*) from auth.users
      where lower(email) = lower(target_email)
        and email_confirmed_at is not null) <> 1 then
    raise exception 'Email did not resolve to exactly one confirmed Auth user';
  end if;

  if not exists (
    select 1 from public.profiles where id = target_user_id
  ) then
    raise exception 'Signup profile trigger did not initialize the profile';
  end if;

  update public.profiles
  set status = 'active', updated_at = now()
  where id = target_user_id;

  insert into public.user_roles (user_id, role)
  values (target_user_id, 'admin');

  insert into public.audit_logs
    (actor_user_id, action, resource_type, resource_id, metadata)
  values
    (null, 'admin.initial_bootstrap', 'profile', target_user_id::text,
     jsonb_build_object('method', 'owner_sql_editor', 'environment', 'staging'));

end
$bootstrap$;

commit;
```

If the transaction raises an exception, do not weaken the guards. Investigate
the reason first. Keep the SQL Editor execution record as the bootstrap audit
evidence.

## Verify

After commit, sign in through the staging app as that account and call:

```http
GET /api/v1/users/me
Authorization: Bearer <staging_access_token>
```

Confirm the response reports `account_status: active` and `roles: ["admin"]`.
Then verify the admin dashboard is accessible. Also confirm an ordinary
passenger cannot access admin endpoints.

## Ongoing administration

- Do not expose a public admin-registration route.
- Grant additional roles only through an authenticated, audited administrative
  workflow or another owner-controlled process.
- Keep service-role and database credentials in the backend secret store.
- Never copy production users or production credentials into staging.
- The one-time bootstrap guard intentionally refuses to run if any admin role
  already exists; subsequent changes must use the normal admin workflow.
