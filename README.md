# Ethio Bus Ride-Sharing

An Ethiopia-focused bus booking and ride-sharing platform organized as a Flutter/FastAPI monorepo.

## Applications
- Passenger: route and trip search, seat booking, QR tickets, live tracking, notifications, messaging, and incident reporting.
- Driver: assigned trips, passenger manifest, boarding and QR verification, trip status, GPS reporting, messaging, and SOS reporting.
- Operator: fleet and trip oversight, manifests, incident acknowledgement, and operational notifications.
- Admin: platform administration, users, operators, vehicles, routes, trips, audit records, and incident resolution.

## Technology
- Flutter, Riverpod, and GoRouter
- FastAPI and Python
- Supabase PostgreSQL and Supabase Auth
- Firebase Cloud Messaging
- OpenStreetMap
- Render staging and GitHub Actions

## Database status
Database migrations 0001–0010 have previously been applied and verified in the dedicated Supabase project. Migration 0010 covers reminders and incidents. Check migration history before applying any migration; do not reapply recorded migrations.

## Security
- Keep Supabase service-role and Firebase service-account credentials on the backend only.
- Never commit secrets, private keys, environment files, signing keys, or production credentials.
- Enforce authorization and ownership checks in the API and database.
- Use idempotency for booking and payment operations.
- Keep wallet journal entries immutable and auditable.
- Verify QR tickets on the server.
- Treat push notifications as best effort; the in-app notification inbox is the durable record.

## Repository status
This repository has been initialized. The latest reviewed application source archive has not yet been imported. Deployment and Android device testing are not confirmed.

## Next steps
1. Import the latest reviewed source archive.
2. Inspect the repository tree and reconcile migrations without reapplying existing ones.
3. Configure staging secrets in GitHub and Render without exposing them in commits or chat.
4. Run backend tests and Flutter analysis/build workflows.
5. Deploy the staging API and validate passenger, driver, operator, and admin workflows.