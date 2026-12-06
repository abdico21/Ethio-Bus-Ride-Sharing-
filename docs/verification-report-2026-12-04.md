# Ethio Bus verification report — 2026-12-04

## Live Supabase checks

Target: dedicated `Ethio-Bus-Ride-Sharing` project, ref `dsfgquxloatkaewcrobl`.

- Project status: `ACTIVE_HEALTHY`.
- Applied migrations: `20261204194602`, `20261204194623`, `20261204194659`, and `20261204201806` (0001–0004).
- Before migration 0004: `payments` rows = 0, `bookings` rows = 0, open payment attempts = 0, duplicate open-attempt groups = 0.
- After migration 0004: all four payment columns exist; both payment idempotency indexes exist; `payment_webhook_events` exists with RLS enabled; `anon` and `authenticated` have no table grants on the webhook event table.
- Client access check: `payments` and `tickets` have authenticated SELECT grants subject to RLS; authenticated INSERT is false. Backend-only tables `audit_logs`, `payment_webhook_events`, `ticket_scans`, and `wallet_journals` have RLS enabled and no anon/authenticated SELECT or INSERT grants.

## Advisor observations

- Security advisor reports RLS-enabled/no-policy findings for `audit_logs`, `payment_webhook_events`, `ticket_scans`, and `wallet_journals`. These tables are intentionally backend-only and have no anon/authenticated table grants; do not add permissive client policies to silence the informational finding.
- Performance advisor reports 15 foreign keys without covering indexes and 9 currently unused indexes. These are informational findings on the empty/early-stage database; assess query patterns before adding or removing indexes.

## Local backend checks

- `pytest -q`: 28 passed.
- `python -m compileall -q app`: passed.
- These are local unit/route tests, not a substitute for live PostgreSQL concurrency tests or provider sandbox tests.

## Payment and ticket launch gates

- No payment provider adapter is registered; payment initiation fails closed.
- No merchant account or provider secrets are configured; no real charges can be collected.
- Ticket issuance code is mounted and transactionally tied to verified successful payment, but requires a server-only `TICKET_SIGNING_SECRET` of at least 32 bytes.
- Ticket scanning, replay/duplicate-scan prevention, driver/operator scanner authorization, refunds, monitoring, deployment, and Flutter clients remain unfinished.
- No production deployment was performed.


## Passenger app source stage (additional work)

- Added Flutter source at `apps/passenger_app/` for Supabase auth, city/trip discovery, seat selection, temporary holds, booking history, and QR ticket display.
- Added `GET /api/v1/transport/cities` and `GET /api/v1/bookings/trips/{trip_id}/seats`.
- Seat discovery excludes confirmed bookings and unexpired pending holds; only active routes and verified vehicles are exposed.
- Passenger reservation requests use an idempotency key retained for retries of the same selected seat.
- Backend test suite after additions: 32 passed. Python compileall passed.
- Flutter/Dart SDK unavailable in authoring environment; no APK or device verification is claimed.
- Payment provider remains unconfigured; pending seat holds do not create tickets.

## Driver/operator, passenger, and admin source stages

- Driver/operator API and Flutter source scaffolds are present, including server-authoritative QR scan endpoint and owner/assignment-scoped dashboards.
- Passenger Flutter source is present with trip search, seat availability, temporary booking holds, booking history, and ticket display.
- Admin Flutter source is present with server-verified admin role gate, platform dashboard metrics, user directory, pending user/operator/vehicle approvals, and audit activity viewer.
- Admin endpoints are mounted under `/api/v1/admin`; status changes use allow-listed enum values and write audit records.
- Admin user status endpoint protects admin accounts from suspension/rejection and prevents self-suspension.
- Latest backend suite: 35 passed; Python compileall passed; project ZIP integrity passed.
- Flutter/Dart SDK is unavailable in this authoring environment. None of the four Flutter apps has been compiled into an APK or verified on a physical Android device.
- Admin endpoints have unit-level coverage only; new admin SQL has not been executed against the live Supabase database. No admin user role was assigned or provisioned.
- Migration 0005 (ticket scan hardening) is part of the source archive and was applied in the dedicated Supabase project in the prior stage. No additional migration was needed for the admin source stage.
- No Render deployment, production release, payment provider onboarding, or real payment collection was performed.


## Source package reconciliation (2026-12-05)

- Reconciled the source archive with the dedicated Supabase migration history: migration 0006 (`20261204203720_0006_index_foreign_keys`) is present in the live project and is now included in this source package. It adds indexes to 13 foreign-key columns.
- Corrected the Flutter CI app-directory list from `admin_dashboard` to the actual `admin_app` directory so the Admin app is no longer silently skipped.
- Re-ran backend tests against this extracted archive: 35 passed. Python `compileall` passed.
- Flutter/Dart SDK is not installed in this environment; Flutter analysis, APK builds, and physical-device checks remain unverified.
