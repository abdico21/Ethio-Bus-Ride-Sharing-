# Staging Release Readiness Audit

Audit date: 2026-12-15  
Repository: `abdico21/Ethio-Bus-Ride-Sharing-`  
Target branch: `staging`  
Production policy: `main` is registration/guard configuration only; no production application or database deployment is authorized by this audit.

## Changes applied during this audit

- Removed `pull_request` triggers from all four signed Android APK workflows. Signed release jobs now run only from staging pushes or explicit manual dispatch, reducing the risk of exposing Android signing and Supabase build secrets to pull-request code.
- Reduced the Driver, Operator, and Admin APK workflow token permission to `contents: read`; Passenger already uses read-only contents permission.
- Added default-branch guards to the four APK workflow registration copies and the release coordinator so selecting `main` cannot run staging APK builds or staging deployment.
- Made the Operator Android project name explicit and kept its isolated v3 package ID deterministic.
- Hardened the four-APK coordinator with a required-secret preflight, a dispatch timestamp filter to avoid mistaking an old same-commit workflow run for a new run, and both process-health and database-readiness checks after Render deployment.
- Fixed optional admin status filters in the operator-application list and refund-reconciliation queue by omitting the SQL predicate when no filter is supplied and using a typed bound parameter when supplied. This addresses an observed Render 500 (`asyncpg.exceptions.AmbiguousParameterError`) on `GET /api/v1/operator-applications/admin?status=pending` in 9 Dec logs; regression tests were updated for both filters. These fixes still need a passing backend CI run and staging deployment.
- Added payment retry regression tests for terminal payment states, including asserting that failed, cancelled, and refunded attempts do not call the provider adapter.
- Removed Chapa from the staging payment-method catalog. Telebirr remains disabled until official merchant onboarding and a reviewed adapter are available.
- Corrected Firebase setup documentation to match the current Operator/Admin v3 package IDs and recorded the missing backend Firebase Admin credential.
- Closed the obsolete CircleCI-only PR #67. GitHub Actions is the active CI/release path.

## Live Supabase checks

Project `Ethio-Bus-Ride-Sharing` (`dsfgquxloatkaewcrobl`) is `ACTIVE_HEALTHY`.

- 29 migration history entries are recorded through `20261212123624` (`harden_trip_reminder_trigger_search_path`). The history includes migrations for trip tracking, notifications, messages, reminders, incidents, bank-transfer review, and later security hardening.
- All 31 inspected public base tables have RLS enabled.
- Backend-managed tables with no RLS policies also have no `anon` or `authenticated` table grants in the live privilege check. Do not add broad client policies to clear informational linter notices.
- Supabase security advisor warning: leaked-password protection is disabled. Enable it in Supabase Auth password/security settings.
- 43 indexes are currently reported unused. This is a low-traffic staging database; do not drop indexes until representative workload/query-plan evidence exists.

## Live Render checks

The Render service `ethio-bus-api-staging-90so` is on branch `staging`, Free plan, with auto-deploy disabled. Its latest recorded deployment is live.

Environment-variable names observed (values were not read): `DATABASE_URL`, `SUPABASE_URL`, `SUPABASE_JWKS_URL`, `SUPABASE_ISSUER`, `SUPABASE_AUDIENCE`, `TICKET_SIGNING_SECRET`, and `REMINDER_JOB_SECRET`, among others.

- `FIREBASE_SERVICE_ACCOUNT_JSON` is not listed among the service's directly configured environment-variable names. The Render key-list API omits linked environment-group keys, so check whether a linked group supplies it before concluding it is absent. Backend FCM push delivery remains unverified.
- Render logs show successful `GET /health` responses and successful scheduled reminder dispatch requests. The historical deployment check only polled `/health`; the coordinator now also requires `/ready` before reporting deployment success.
- The Render service is a Free staging instance and has no production SLA.

## Remaining release blockers / unverified work

1. **GitHub Actions run:** no successful coordinated build/test/release run has been returned for the current staging commits. The GitHub Actions coordinator must be manually dispatched on `staging`; connector access did not expose a workflow-dispatch action.
2. **Required GitHub Actions secrets:** the coordinator preflight checks `RENDER_STAGING_DEPLOY_HOOK_URL`, `ETHIO_BUS_SUPABASE_ANON_KEY`, `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`. Secret values are intentionally not read or printed.
3. **Firebase push:** configure the Firebase Admin service-account JSON as a backend-only Render secret and inject each app's matching Android Firebase configuration into the generated builds. Do not commit credentials.
4. **Payments:** no payment adapter is registered. Telebirr requires approved merchant onboarding, official API documentation, test credentials, webhook verification, and end-to-end reconciliation tests. No live payment collection is enabled.
5. **Ride-sharing:** database tables exist for shared rides and ride requests, but the current mounted FastAPI v1 router does not mount a dedicated shared-rides/ride-requests API module. This is a functional feature gap.
6. **Mobile validation:** the four APKs still require successful CI builds, package/signature inspection, installation/update checks, and real-device testing of sign-in, booking, QR scanning, incident escalation, GPS, notifications, and messaging.
7. **Backend deployment validation:** deploy the latest staging commit, then verify `/ready` and retest the operator application admin filter to confirm the historical asyncpg 500 is gone.
8. **Operations:** verify backup/restore, monitoring/alerts, privacy policy, terms, support escalation, and local emergency guidance before any public launch.

## Release decision

**Not production-ready.** The database is healthy and its migration history is current, and staging CI/release safeguards have been improved. Do not announce or distribute a new CI-built release until the GitHub Actions coordinator completes successfully and the mobile/device acceptance checks pass.
