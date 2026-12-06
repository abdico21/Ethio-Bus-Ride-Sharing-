# Flutter safety and reminder update

## Included in this source update

- Passenger incident reports now offer an opt-in, one-time foreground GPS fix.
- Driver incident reports now offer the same opt-in GPS attachment; the driver app already includes `geolocator` for trip location reporting.
- If location services are off, permission is denied, or location lookup times out, the incident form still submits without coordinates.
- Passenger Bookings now displays the server-scheduled 24-hour and 2-hour trip reminder records, including scheduled/sent state and local scheduled time.
- Added `GET /api/v1/bookings/me/reminders`, scoped to the authenticated passenger and their bookings.
- Added Android manifest permission guidance to `apps/README.md`.

## Required activation

1. Apply `supabase/migrations/20261205120000_0010_reminders_and_incidents.sql` to the dedicated Ethio Bus Supabase project. The reminder endpoint depends on `trip_reminders` created by this migration.
2. Generate Android platform folders if they are not present (`flutter create --platforms android .` from each app directory).
3. Add coarse and fine location permissions to the passenger and driver Android manifests. No background-location permission is needed for incident reports.
4. Run `flutter pub get` in Passenger, Driver, Operator, and Admin apps.
5. Test permission granted, denied, permanently denied, GPS disabled, GPS timeout, and successful GPS attachment on physical Android devices.
6. Confirm reminder rows are generated when bookings transition to `confirmed`; run the scheduled reminder workflow and verify in-app notifications and push delivery independently.

## Verification in this environment

- Backend pytest: 71 passed.
- Backend Python compileall: passed.
- Flutter/Dart SDK: not installed; Flutter analyzer, formatter, APK builds, and device tests were not run.
- Supabase migration 0010 and Render deployment were not applied by this source-only update.

## Safety limitation

The incident report is not an emergency dispatch service. In immediate danger, users must contact local emergency services directly. GPS is optional and captured only at report time; it is not continuous passenger tracking.
