# Deployment checklist

## Supabase
1. Create a dedicated staging project.
2. Apply reviewed SQL migrations.
3. Enable RLS on all exposed tables.
4. Configure Auth redirect URLs and email settings.
5. Keep service-role and database credentials in server secrets only.
6. Configure backups/export and test restore procedures.

## Render staging

A Render Blueprint is provided at the repository root in `render.yaml`.
It defines a Free web service named `ethio-bus-api-staging`, deploys only the
`backend/` directory, and configures `/health` as the process health check.

1. Push this repository to GitHub, then in Render choose **New → Blueprint** and
   select the repository containing `render.yaml`. Review the service settings
   before creating it. This does not modify the Supabase database or any other app.
2. In the new Render service's environment settings, set `DATABASE_URL` to the
   dedicated Ethio Bus Supabase **Session pooler** connection string. Use the
   SQLAlchemy async driver form `postgresql+asyncpg://...`. Do not use the local
   placeholder from `.env.example`. URL-encode special characters in the password.
3. Keep the Supabase URL, JWKS URL, issuer and audience aligned with the same
   dedicated project. The Blueprint supplies the known non-secret project values.
4. Render generates `TICKET_SIGNING_SECRET` for this service. Keep it server-side;
   never copy it into Flutter, GitHub source, or chat.
5. After deployment, verify `GET /health` and then `GET /ready`. `/health` proves
   the process responds; `/ready` proves the API can connect to PostgreSQL.
6. Test an authenticated request to `/api/v1/users/me` using a test passenger
   account. Verify database-backed roles and account status before exposing the API
   to app users.

**Important:** the Render Free instance can sleep when idle and has no production
SLA. It is suitable for staging and development, not a reliability guarantee for
live transport operations. The Blueprint does not contain database passwords or
service-role keys. Never add those to Git or a mobile app.

`CORS_ORIGINS` accepts either a JSON array or comma-separated origins. It is set
empty in the Blueprint because the current clients are native Flutter apps; add
only exact trusted origins if a browser client is introduced.

## Render manual fallback
If using the dashboard instead of the Blueprint, set the service root directory
to `backend`, build command to `pip install -r requirements.txt`, start command to
`uvicorn app.main:app --host 0.0.0.0 --port $PORT`, and health check path to `/health`.

## Firebase
1. Create a Firebase project.
2. Register Android app IDs separately for each Flutter app as appropriate.
3. Configure Firebase Cloud Messaging.
4. Keep service-account credentials out of Git.
5. Test token refresh and notification delivery on real Android devices.

## Release gates
- automated tests pass
- dependency and secret scans pass
- RLS and authorization tests pass
- payment reconciliation verified in sandbox
- QR replay/duplicate scan tests pass
- database migration and restore tested
- privacy policy, terms, support and incident process prepared


## Booking cancellation behavior

Passengers may cancel only their own `pending` booking through `POST /api/v1/bookings/{booking_id}/cancel`. The API rejects cancellation if a payment is initiated, pending, or succeeded, and it does not cancel confirmed bookings. Those cases require a configured payment provider and a reviewed refund/reconciliation workflow.
