# Scheduled trip reminders and safety incidents

## Scheduled reminders

When a booking changes from a non-confirmed state to `confirmed`, migration 0010's database trigger creates up to two reminder rows for the passenger: 24 hours and 2 hours before the scheduled departure. A reminder is not created when its scheduled time has already passed. The internal dispatcher processes at most 100 due rows per invocation, locks rows with `SKIP LOCKED`, checks that the booking is still confirmed and the trip is scheduled/boarding, writes the durable in-app notification and marks the reminder sent in one database transaction. FCM delivery is best-effort after commit.

The GitHub Actions workflow `.github/workflows/trip-reminders.yml` is currently manual-dispatch only on the `staging` branch. GitHub scheduled workflows run from the repository's default branch (`main`), so adding a cron schedule to `staging` would not execute. The default branch is intentionally left untouched to protect production. Configure:

- Backend environment variable `REMINDER_JOB_SECRET`: a long random value. It is not currently present in the staging Render service, so the endpoint correctly fails closed until it is configured.
- GitHub Actions secret `ETHIO_BUS_API_BASE_URL`: API origin, for example `https://your-service.example` (no `/api/v1` suffix).
- GitHub Actions secret `REMINDER_JOB_SECRET`: the same value as the backend secret.

The dispatcher endpoint is `POST /api/v1/internal/jobs/trip-reminders/dispatch` and requires `X-Job-Secret`. It fails closed if the backend secret is unset. Do not put this secret in Flutter, source control, logs or a public URL. The staging workflow can be run manually after both secrets are configured. A recurring scheduler still needs to be connected without changing the production default branch; any free external scheduler must keep the job secret private.

## Incident reporting / SOS

`POST /api/v1/incidents` accepts `trip_id`, `category`, `severity`, `description`, and optional latitude/longitude. Categories are `medical`, `accident`, `safety`, `vehicle_breakdown`, `road_hazard`, `other`; severities are `low`, `medium`, `high`, `critical`. Coordinates must be supplied together and within geographic bounds.

Only an active passenger with a confirmed/completed booking on the trip or the active driver assigned to the trip can report. `GET /api/v1/incidents/mine` returns the reporter's own reports. Admins can review `GET /api/v1/incidents` and update `PATCH /api/v1/incidents/{incident_id}/status` to `acknowledged` or `resolved`; resolving requires a resolution note and writes an audit record. New incidents create durable inbox notifications for active admins, the owning operator, and the assigned driver when the driver is not the reporter. FCM push is best-effort.

This is an incident-reporting workflow, not an emergency call center, dispatch service, ambulance/police integration, or guaranteed 24/7 response. Mobile UI must clearly tell a user facing immediate danger or a medical emergency to contact local emergency services directly. Do not represent an in-app SOS report as a request for help that is guaranteed to be received or acted upon.

## Database and deployment

Migration `20261205164746_0010_reminders_and_incidents.sql` is already applied to the staging database. The tables have RLS enabled and direct `anon`/`authenticated` privileges revoked; all operations pass through the authenticated FastAPI service. Existing confirmed bookings are not backfilled by the trigger; it schedules reminders on future transitions to `confirmed`.


## Mobile safety workflow integration

The passenger and driver Flutter clients now expose a trip-linked incident form and a
"My reports" view backed by `POST /api/v1/incidents` and `GET /api/v1/incidents/mine`.
The operator client has a fleet incident list backed by `GET /api/v1/incidents/operator`;
the endpoint scopes results through the signed-in operator's owned organizations and
their vehicles/trips. Operators can acknowledge open incidents for their own fleet;
admins can acknowledge or resolve incidents through the Safety tab, with a required
resolution note for resolution.

The incident form accepts the trip ID supplied by the selected booking (passenger)
or assigned trip (driver). Passenger and driver clients support optional GPS attachment.
Android permission prompts, device behavior, and location accuracy still require
physical-device validation.

Migration `0010_reminders_and_incidents` must be applied before using these endpoints.
The scheduled reminder worker is separate from the incident UI. Android builds and
device-level workflows still need validation.


## Incident escalation and acknowledgement

When a passenger or assigned driver reports an incident, the API writes the incident and durable inbox notifications in the same database transaction. Recipients include active administrators, the operator account that owns the trip vehicle, and the assigned driver when the driver did not submit the report. FCM delivery is best-effort after commit; the in-app notification inbox remains the durable record.

The owning operator can acknowledge an open incident with `PATCH /api/v1/incidents/{incident_id}/acknowledge`. The endpoint verifies fleet ownership in the update query, records an audit event, and notifies the reporter. An operator cannot acknowledge an incident belonging to another operator. Administrators retain the ability to acknowledge or resolve incidents through `PATCH /api/v1/incidents/{incident_id}/status`; resolution requires a non-empty resolution note and sends a notification to the reporter and owning operator.

Incident status is tracked as `open`, `acknowledged`, or `resolved`. These are workflow records and notifications, not an emergency dispatch service or a guarantee of real-time human response. In immediate danger, users must contact local emergency services directly.
