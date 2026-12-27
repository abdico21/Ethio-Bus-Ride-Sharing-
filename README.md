# Ethio Bus Ride-Sharing

A modular transportation platform for Ethiopia: passenger rides, driver operations,
bus operator ticketing, and administration.

## Repository layout
- `apps/`: Flutter passenger, driver, operator, and admin applications
- `packages/`: shared Flutter packages
- `backend/`: FastAPI service
- `supabase/`: SQL migrations, seed data, and Supabase configuration
- `firebase/`: Firebase setup documentation (never commit private service-account keys)
- `docs/`: architecture and deployment documentation
- `.github/workflows/`: CI workflows

## Current status
This repository is an actively developed staging platform with four Flutter Android apps:
Passenger, Driver, Operator, and Admin. The automated GitHub Actions pipeline published
staging Release 62 on 2026-12-26, including four signed APKs and SHA-256 manifests.
The staging backend is deployed on Render Free and the dedicated Supabase staging database
is healthy. Staging releases are not production releases; production remains separate and
must not be changed by staging workflows.

The platform includes passenger booking, driver/operator trip operations, admin review,
manual Ethiopian bank-transfer review, wallet foundations, signed QR tickets, PDF receipts,
and six language catalogs (English, Amharic, Afaan Oromo, Tigrinya, Somali, Afar).
The catalogs are present, but complete localization of every screen and workflow, on-device
locale persistence/rendering checks, and fluent-speaker translation review remain open
acceptance work tracked in [issue #82](https://github.com/abdico21/Ethio-Bus-Ride-Sharing-/issues/82).
No live Telebirr, CBE, or Chapa payment gateway is enabled. SMS/email delivery, push
notification delivery, shared-ride matching, monitoring, backups, and production security
readiness require separate verification or completion before public launch.

## Prerequisites
- Flutter stable SDK
- Python 3.12+
- PostgreSQL (or a Supabase project)
- Git

## Backend local development
```bash
cd backend
python -m venv .venv
# Linux/macOS: source .venv/bin/activate
# Windows: .venv\\Scripts\\activate
pip install -r requirements.txt
cp .env.example .env
uvicorn app.main:app --reload
```
API docs: http://127.0.0.1:8000/docs

## Flutter applications
The repository contains four Flutter Android apps in `apps/passenger_app`,
`apps/driver_app`, `apps/operator_app`, and `apps/admin_app`. Release 62 has been built, published as a staging prerelease, and confirmed functional on physical Android devices across Passenger, Driver, Operator, and Admin. Use the official assets in the
[Release 62 page](https://github.com/abdico21/Ethio-Bus-Ride-Sharing-/releases/tag/ethio-bus-staging-apks-62).
New releases still require physical-device acceptance testing before production consideration.

## Security
Never commit `.env`, Supabase service-role keys, Firebase service-account JSON,
signing keys, payment secrets, or production credentials. Use server-side secrets
only for privileged operations. Enable RLS on every exposed Supabase table.

## Latest development stage: passenger-driver messaging

The source now includes booking-scoped messaging for the passenger who owns a confirmed booking and the driver assigned to its trip. Both Flutter clients include conversation screens; the backend enforces participant access, active-trip send rules, a 2,000-character message limit, and a 20-message-per-minute sender limit. Migration `0009_booking_messages` is recorded in the current staging database; verify migration history separately in any other environment before enabling these endpoints. See `docs/messaging.md`.

## Current implementation status

- Dedicated Supabase project: created and healthy (`dsfgquxloatkaewcrobl`).
- Database foundation: the dedicated Ethio Bus Supabase staging project is currently ACTIVE_HEALTHY. The live migration ledger contains 34 entries and the public schema has 37 base tables, all with RLS enabled. The three migration filenames were reconciled with the already-applied staging ledger by PR #123; no database migration was re-applied. Always compare the repository migration versions with the live ledger before applying changes.
- Signup: new Supabase Auth users receive a default passenger profile and passenger role.
- Security: profile status and role assignments cannot be changed by ordinary authenticated clients; wallet journals are append-only and balanced at transaction commit.
- FastAPI authentication: Supabase JWT verification through the project's JWKS endpoint.
- FastAPI authorization: current profile status and role assignments are read from PostgreSQL; token role claims and user-editable metadata are not used for app-role decisions.
- Account access: pending passengers can browse routes and trips; suspended and rejected accounts are blocked. Role-specific and state-changing operations use a stricter active-account requirement; the user's own profile endpoint remains available to show account status.
- Read APIs: `GET /api/v1/users/me`, `GET /api/v1/transport/routes`, `GET /api/v1/transport/trips`, and `GET /api/v1/transport/cities`.
- Compatibility: `GET /api/v1/system/me` remains as a hidden-schema alias and returns database-backed user context.
- Remaining readiness: complete shared-ride matching APIs; integrate and sandbox-test an approved payment gateway; verify SMS, email, and push delivery end to end; add crash reporting, monitoring, backups, production security review, and branch/migration governance. Release 62's staging API smoke checks, Flutter CI, signed APK builds, and Android 15 emulator installation checks passed; all four apps were also confirmed functional by the user on physical Android devices.

Do not commit real database passwords, Supabase secret keys, or payment-provider credentials. Configure them only as deployment secrets.

## Backend progress: passenger booking foundation

The FastAPI backend now includes database-backed account/role authorization, authenticated route and trip discovery, and the first passenger booking endpoints:

- `POST /api/v1/bookings` creates a pending seat hold. Send `Idempotency-Key` (8–128 characters) and `trip_id` + `seat_id`.
- `GET /api/v1/bookings/me` lists only the signed-in passenger's bookings.
- `POST /api/v1/bookings/{booking_id}/cancel` releases only the passenger's own unpaid pending hold; confirmed or payment-in-progress bookings are rejected.
- `GET /api/v1/payments/providers` reports only server-registered payment adapters; it currently returns no providers because none are configured.
- The server derives fare and currency from the selected trip; clients cannot set either value.
- A seat-row lock serializes simultaneous requests for the same seat. A partial unique index in PostgreSQL remains the final concurrency guard.
- Repeating the same passenger/idempotency key and same booking returns the original booking. Reusing the key for a different seat/trip returns HTTP 409.
- Pending seat holds older than 10 minutes are released when another passenger requests that seat. The booking list reports `hold_expired` for stale pending holds.

This is a reservation hold only. Payment confirmation, ticket issuance, automated background expiry, and end-to-end concurrent database tests are not implemented yet. Do not treat a pending booking as a paid ticket.

### Booking request example

```http
POST /api/v1/bookings
Authorization: Bearer <Supabase access token>
Idempotency-Key: passenger-request-unique-0001
Content-Type: application/json

{
  "trip_id": "<trip UUID>",
  "seat_id": "<seat UUID>"
}
```

## Backend progress: provider-neutral payment API (provider disabled)

The payment foundation is now mounted in the FastAPI v1 router and reuses the existing
Supabase-JWT/database-role passenger dependency and PostgreSQL session:

- `POST /api/v1/bookings/{booking_id}/payments` starts a payment attempt using the
  booking's server-side amount and currency. Requires `Idempotency-Key` and a provider
  code in the request body; clients cannot submit the charge amount or payer identity.
- `GET /api/v1/payments/{payment_id}` returns only a payment owned by the signed-in passenger.
- `POST /api/v1/payments/webhooks/{provider}` verifies the provider signature, performs
  a server-to-server transaction lookup, checks the configured merchant account, and
  validates amount/currency before updating a booking.
- Webhook event IDs are deduplicated in `payment_webhook_events`.
- The provider registry is empty by default. Payment initiation therefore returns HTTP
  503 (`payment_provider_not_configured`) rather than pretending to collect money.

**Not enabled:** no TeleBirr/Chapa adapter, merchant credentials, real charges, or
automatic refund reconciliation. Migration `0004_payment_idempotency_and_webhook_events`
was applied and verified on the dedicated Ethio Bus Supabase project only. It adds
payment idempotency and checkout metadata, prevents concurrent open attempts per booking,
and stores deduplicated webhook event metadata in an RLS-enabled table with no client grants.

## Backend progress: signed ticket issuance

- A ticket is created only after a server-to-server provider transaction lookup confirms
  the expected merchant, amount, currency, and successful payment, and the booking is
  confirmed within the same database transaction.
- Ticket creation is idempotent per booking using the existing unique `tickets.booking_id`.
- QR payloads contain versioned claims and an HMAC-SHA256 signature. The signing secret
  must be at least 32 bytes and is read only from the backend environment variable
  `TICKET_SIGNING_SECRET`.
- `GET /api/v1/tickets/me` lists the signed-in passenger's tickets;
  `GET /api/v1/tickets/{ticket_id}` returns one ticket only to its owner.
- Late successful payments do not receive tickets and are flagged for refund review.

Ticket issuance is implemented but cannot run until a payment provider adapter and a
strong `TICKET_SIGNING_SECRET` are configured. QR scan verification, duplicate-scan
prevention, and operator/driver scanner authorization are implemented. Refund automation
remains future work. No payment provider is configured, and no real charges are enabled.


## Driver/operator QR scanning stage

The backend exposes `POST /api/v1/tickets/scan`. It enforces driver assignment or operator ownership, validates signed QR payloads against the stored ticket, checks booking and trip state, records scan outcomes, and prevents repeat acceptance. See `docs/ticket-scan-flow.md`. Migration `0005_ticket_scan_hardening.sql` adds supporting indexes and the database-level one-accepted-scan constraint; it must be applied to the dedicated Ethio Bus project before deploying this stage.


## Driver and Operator app source stage

Initial Flutter source is available in `apps/driver_app` and `apps/operator_app`. The FastAPI backend exposes owner-scoped driver trip and operator fleet dashboards, a confirmed-passenger manifest for the assigned driver, and audited driver trip-status transitions (scheduled → boarding → in_progress → completed). QR scans are verified server-side and offline scans are never accepted. See `docs/driver-operator-apps.md` for API details and remaining Android release checks. Release 62 builds and physical-device validation cover all four apps; new changes still require fresh build and device acceptance tests.


## Passenger app

The Passenger Flutter app is in `apps/passenger_app/`. It supports passenger sign-in and account creation, route search by city, trip search, seat availability, idempotent temporary seat holds, booking history, and issued QR ticket display. No automated payment-provider adapter is configured. Manual bank-transfer and wallet review workflows are available in staging; a pending reservation is not a paid booking and does not create a ticket. See `apps/README.md` for Android setup.

Admin App operations are documented in `docs/admin-app.md`.


## Live trip tracking (migration 0007)

The driver can report GPS points only for an assigned trip in `boarding` or `in_progress` state. The API rejects out-of-range coordinates and stale/future client timestamps. Passengers can read the latest point only when they own a confirmed booking; operators can read locations only for trips attached to their own operator fleet. Location data is server-only (RLS enabled, direct anon/authenticated access revoked). The tracking API returns the scheduled `arrival_estimate_at`; it does not calculate a live traffic-aware ETA. Apply migration `20261205090000_0007_trip_location_tracking.sql` before using these endpoints.


## Mobile live tracking
The passenger, driver and operator Flutter source now includes OpenStreetMap map screens. Driver location sharing is foreground-only and runs during boarding/in-progress while the trip screen remains open. Passenger tracking requires a confirmed booking; operator tracking is limited by the API to the operator's fleet. See `docs/live-tracking.md` for platform permissions, tile policy and limitations. Release 62 was built and physically validated across the four apps; changes to this feature still require targeted regression tests.

## Notifications

The passenger inbox and authenticated FCM device registration are documented in `docs/notifications.md`. Apply Supabase migration `0008_notifications_and_devices` before deploying these endpoints. FCM delivery requires Firebase native app configuration and the backend-only `FIREBASE_SERVICE_ACCOUNT_JSON` secret; without it, the durable in-app inbox still works.


### Safety incidents and trip reminders

- Passengers with a confirmed/completed booking and assigned drivers can report trip incidents; only admins can view the global queue and acknowledge/resolve incidents.
- Reminder rows are scheduled automatically when a booking is confirmed (24-hour and 2-hour lead times). A GitHub Actions cron workflow dispatches due reminders every 15 minutes.
- Configure backend `REMINDER_JOB_SECRET` and GitHub repository secrets `ETHIO_BUS_API_BASE_URL` and `REMINDER_JOB_SECRET` before enabling the workflow. Keep the secret server-side only.
- SOS/incident reporting is not emergency dispatch. The user interface must tell users to contact local emergency services directly for immediate danger or medical emergencies.


## Mobile safety incident screens

Passenger and driver apps include trip-linked incident reporting and personal report
history. Operators can view incidents for their own fleet only; admins can acknowledge
and resolve reports with a required resolution note. The feature depends on migration
`20261205120000_0010_reminders_and_incidents`, which is recorded in the current staging database. The app forms currently do not capture
GPS automatically, and Flutter Android builds/device tests have not been run.


## Firebase notifications

See [Firebase Cloud Messaging setup for all four apps](docs/firebase-all-apps.md) for Android configuration and verification steps.
