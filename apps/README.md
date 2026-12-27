# Flutter applications

The repository contains four Flutter Android apps (Passenger, Driver, Operator and Admin):

- `passenger_app/` — passenger sign-in/account creation, city and trip search, seat availability, temporary booking holds, booking history, and QR ticket display.
- `driver_app/` — Supabase email/password sign-in, server-filtered assigned trips, QR camera scanner.
- `operator_app/` — Supabase email/password sign-in, owner-scoped fleet/trip overview, QR camera scanner.
- `admin_app/` — restricted admin sign-in, server-verified admin role, platform metrics, user/vehicle/operator approval actions, and audit activity viewer.

## Generate Android platform folders

The official staging pipeline generates and signs the four Android APKs; local developers may still need to generate platform folders on their own development machines. On a machine with Flutter installed, from each app folder run:

```bash
flutter create --platforms android .
flutter pub get
```

Then ensure `android/app/src/main/AndroidManifest.xml` includes camera permission inside the manifest element:

```xml
<uses-permission android:name="android.permission.CAMERA" />
```

## Run on Android

Use the dedicated Ethio Bus Supabase project values. Never use WiseSell AI credentials or production project keys.

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://dsfgquxloatkaewcrobl.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_PUBLISHABLE_OR_ANON_KEY \
  --dart-define=API_BASE_URL=https://YOUR-ETHIO-BUS-API/api/v1
```

For a local Android emulator, the API default is `http://10.0.2.2:8000/api/v1`. A physical Android phone needs a reachable HTTPS API URL or the computer's LAN address.

The signed-in passenger receives the default passenger role from the signup trigger. Driver/operator accounts must already have active, database-assigned roles. The apps do not provide self-service role elevation. Scanner results are authoritative only after the backend responds `accepted`; network failures and offline scans are never treated as valid boarding.

## Notes

- Four signed Android APKs are published in staging [Release 62](https://github.com/abdico21/Ethio-Bus-Ride-Sharing-/releases/tag/ethio-bus-staging-apks-62). The release workflow validates Flutter analysis/tests, signed APKs, package IDs and Android 15 emulator installation.
- The user has validated Release 62 on physical Android devices and confirmed all four apps functional; every subsequent build still needs acceptance testing after changes.
- Supplied role-specific launcher artwork is integrated in the staging build pipeline. Artwork is preserved and proportionally resized for Android launcher density assets.
- Crash reporting, production monitoring, backup verification, and production security review remain separate readiness tasks. Release 62 staging device acceptance is complete.
- `mobile_scanner` camera permission and runtime behavior must be verified on target Android devices.


## Passenger app

The passenger app calls `GET /transport/cities`, `GET /transport/trips`, `GET /bookings/trips/{trip_id}/seats`, `POST /bookings`, `GET /bookings/me`, and `GET /tickets/me`. Booking requests use an `Idempotency-Key`. Seat holds expire after ten minutes. The current payment registry has no provider adapter, so the app clearly labels a reservation as an unpaid temporary hold; it does not pretend that a ticket exists until payment is confirmed and the backend issues one.

Create Android platform files and run it from `passenger_app/` with the same `flutter create --platforms android .` and `flutter pub get` commands above.


## Admin app

The admin app calls `GET /users/me` to confirm the database-backed `admin` role before opening its console. It uses `GET /admin/dashboard`, `GET /admin/users`, and `GET /admin/activity`; approval actions use the protected `/admin/*/status` endpoints. Admin access is never granted by a client-side setting or a JWT role string. Create or assign the initial admin role only through a trusted, audited database administration process; do not expose role assignment in the app.

## Safety and trip reminders

Passenger and Driver incident forms can optionally attach a one-time foreground GPS fix. Location is requested only after the user submits an incident, can be disabled with the form switch, and is sent only with that incident request. The apps do not continuously track a passenger for SOS. The driver trip-tracking feature remains a separate trip operation.

When generating Android platform folders, add the following permissions to each app's `android/app/src/main/AndroidManifest.xml` (inside the top-level `<manifest>` element). The passenger app needs location for optional incident coordinates; the driver app already uses location for trip tracking and now also uses it for incident reports.

```xml
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
```

No background-location permission is required for incident submission. Test the runtime permission prompt, denied-permission fallback, disabled GPS fallback, and successful coordinate submission on a physical Android device.

The Passenger Bookings page includes scheduled 24-hour and 2-hour reminders. Its API reads `GET /bookings/me/reminders`; the `0010_reminders_and_incidents` migration must be applied before this endpoint can return data. A reminder marked `Scheduled` is not proof that an FCM push has reached the device; it indicates that the database reminder row has not yet been marked sent.
