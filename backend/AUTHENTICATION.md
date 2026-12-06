# Supabase authentication and authorization

## Staging configuration

Configure these backend-only environment variables on the staging API from the
dedicated Ethio Bus Ride-Sharing Supabase project:

- `SUPABASE_JWKS_URL`: the project's Auth JWKS endpoint.
- `SUPABASE_ISSUER`: the exact issuer URL for the project's Auth service.
- `SUPABASE_AUDIENCE`: normally `authenticated`.
- `DATABASE_URL`: the staging database connection string.

The API validates Supabase access-token signatures using the configured JWKS,
and checks expiry, subject, issuer, and audience. The verifier currently permits
ES256 and RS256. Confirm the project's active signing key configuration and
issuer/JWKS URLs whenever Auth signing settings change.

## Current-user endpoint

Send the Supabase access token as a bearer token:

```http
GET /api/v1/users/me
Authorization: Bearer <supabase_access_token>
```

This endpoint returns the authenticated user's database-backed profile,
account status, and assigned application roles. The legacy
`GET /api/v1/system/me` compatibility alias is also available but is hidden
from the generated OpenAPI schema.

A valid JWT is not sufficient by itself: the matching row in
`public.profiles` must already exist. If the profile is missing, the API
returns HTTP 403 until the account provisioning flow initializes it.

## Application roles and account status

Application roles are loaded from `public.user_roles`, not from user-editable
JWT metadata. Use the backend dependency `require_roles(...)` to protect
role-specific operations. It requires an active account and at least one
matching database-assigned role. Use `require_accessible_user` for read
operations that allow pending accounts, and `require_active_user` for
operations that require approval.

The current policy distinguishes:

- `pending`: may access endpoints explicitly using
  `require_accessible_user`; cannot perform active-account operations.
- `active`: may proceed subject to the endpoint's role and ownership checks.
- `suspended` and `rejected`: blocked from transport access.

Every business endpoint must enforce both the appropriate role and resource
ownership. Do not trust client-supplied user IDs for ownership decisions; use
the subject from the verified token and constrain database queries accordingly.

## Database and client security

- Keep Supabase service-role credentials and database credentials exclusively
  in the backend host's secret store.
- Never embed privileged credentials in Passenger, Driver, Operator, or Admin
  Flutter applications.
- Keep row-level security enabled. Add narrowly scoped policies only when a
  direct client access path is intentionally required and has been reviewed.
- Server-side privileged database access must still enforce verified-user,
  role, and resource-ownership constraints in application code.
- Do not authorize using `user_metadata` or `raw_user_meta_data`; users can
  edit those values.
- Assign roles only through trusted administrative provisioning workflows.

## Staging validation checklist

Before release, verify with real staging Auth accounts and controlled staging
data:

1. Missing, malformed, expired, wrong-issuer, and wrong-audience tokens are
   rejected.
2. A valid user with an initialized profile can read only their own profile.
3. Pending, active, suspended, and rejected account states behave as described.
4. Passenger, driver, operator, and admin permissions are isolated.
5. Users cannot access another user's bookings, tickets, messages, wallet, or
   profile by changing request IDs.
6. Payment checkout remains unavailable until an approved provider adapter and
   merchant configuration are installed.

Unit tests do not replace these live integration tests. Do not use production
accounts, production data, or production credentials for staging validation.
