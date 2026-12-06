# Driver and Operator app stage

## Backend endpoints

All endpoints are under `/api/v1` and require a Supabase access token.

- `GET /crew/driver/trips` — requires an active account with the database-backed `driver` role; SQL is restricted to `bus_trips.driver_user_id = auth user`.
- `GET /crew/operator/overview` — requires an active account with the database-backed `operator` role; organizations are restricted to `operators.owner_user_id = auth user`, with their linked vehicles and trips.
- `POST /tickets/scan` — requires active driver/operator role and enforces assigned-driver or organization-owner scope before ticket admission.

The APIs return read-only dashboard data. They do not let a driver or operator create or reassign trips, change vehicle verification, or grant roles.

## Android apps

`apps/driver_app` and `apps/operator_app` provide initial Flutter source for sign-in, dashboards, and camera scanning. Both use Supabase Auth for sessions and send the access token as a Bearer token to FastAPI.

A scan is submitted to the server. The server verifies signature, stored ticket payload, booking state, trip boarding state, assignment/ownership and one-time scan status. The mobile app shows accepted only when the API explicitly returns `result=accepted`. Connectivity errors remain unverified and must not permit boarding.

## Remaining before device release

- Generate Android platform folders using Flutter SDK and add camera permission.
- Run `flutter pub get`, `flutter analyze`, and Android builds for both apps.
- Test on physical devices, including denied camera permission, low light, slow network, duplicate QR, revoked ticket, wrong trip and offline conditions.
- Configure server-only `TICKET_SIGNING_SECRET` consistently with the ticket issuer.
- Run Flutter tooling and Android builds for the updated driver app; Flutter SDK was not available in the source-validation environment.
- Add push notifications, telemetry, release signing and privacy review.

No APK or production deployment is included in this stage.

## Driver trip operations API

- `GET /api/v1/crew/driver/trips` lists trips assigned to the authenticated driver.
- `GET /api/v1/crew/driver/trips/{trip_id}/manifest` returns confirmed passengers, seat codes, ticket state and boarding time. Only the assigned driver can access the manifest.
- `PATCH /api/v1/crew/driver/trips/{trip_id}/status` accepts `{"status":"boarding"}`, `{"status":"in_progress"}` or `{"status":"completed"}`. Driver transitions are limited to scheduled → boarding → in_progress → completed. Every actual change is audited; repeated requests for the current state are idempotent.
- `POST /api/v1/tickets/scan` remains the boarding validation endpoint. Only a driver assigned to the ticket's trip (or the owning operator) can scan; accepted scans are one-time.

Drivers cannot cancel trips or change assignments through these endpoints. Those actions remain with authorized operator/admin workflows.

## Driver app trip workflow

The Driver App now opens each assigned trip into an operations screen. It loads the server-authorized passenger manifest, shows confirmed/boarded/remaining counts and ticket states, and refreshes the manifest after returning from QR scanning. Driver status actions follow the API lifecycle: scheduled → boarding → in_progress → completed. Ticket scanning is enabled only while boarding or in progress. Every scan still requires an online server response; a network failure is never shown as accepted.

The app sends the active Supabase access token as a Bearer token for manifest and status requests. The server remains authoritative for assignment, role, ticket validity and lifecycle transitions. Passenger contact details are shown only in the assigned driver's manifest response.

## Operator trip manifest

The Operator App reads fleet and scheduled-trip summaries from `GET /api/v1/crew/operator/overview`. Selecting a trip loads `GET /api/v1/crew/operator/trips/{trip_id}/manifest`, which returns confirmed passenger names, contact numbers, seat codes, ticket status, and boarded counts. The API scopes the trip through the vehicle's operator organization and the authenticated operator owner. This screen is read-only; trip lifecycle changes remain in the assigned Driver App, and boarding is recorded only by a server-verified ticket scan.

## Safety incidents and scheduled trip reminders

Passengers with a confirmed/completed booking and the driver assigned to a trip can submit a safety incident using `POST /api/v1/incidents`. Reports support medical, accident, safety, vehicle breakdown, road hazard and other categories, a severity level, a short description and optional paired GPS coordinates. Reporters can review their own reports at `GET /api/v1/incidents/mine`; administrators can triage the queue at `GET /api/v1/incidents` and acknowledge or resolve reports through `PATCH /api/v1/incidents/{id}/status`. A resolution note is required to resolve an incident. The API is a reporting and notification workflow, not an emergency-dispatch service; the app must instruct users to contact local emergency services directly when immediate help is needed.

Migration `20261205120000_0010_reminders_and_incidents.sql` creates the durable reminder queue and incident table. A database trigger schedules 24-hour and 2-hour reminders when a booking changes to `confirmed`. A GitHub Actions workflow runs every 15 minutes and calls the internal reminder dispatcher. Configure repository secrets `ETHIO_BUS_API_BASE_URL` and `REMINDER_JOB_SECRET`, and set the same long random value as the backend `REMINDER_JOB_SECRET`. The dispatcher fails closed if the secret is missing or invalid. Disable the workflow until the migration and backend deployment are complete.
