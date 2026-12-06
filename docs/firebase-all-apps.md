# Firebase Cloud Messaging setup for all Ethio Bus apps

The Passenger, Driver, Operator and Admin Flutter apps now share the same authenticated device-registration flow and notification inbox API.

## Flutter dependencies and behavior

Each app includes `firebase_core` and `firebase_messaging`. After a signed-in home screen opens, the app:
1. Attempts native Firebase initialization (Firebase is optional for local development).
2. Requests notification permission.
3. Retrieves the FCM token and registers it with `POST /api/v1/notifications/devices` using the current Supabase access token.
4. Re-registers when Firebase rotates the token.
5. Unregisters the current token on sign-out.
6. Provides a Notifications screen backed by `GET /api/v1/notifications`; users can mark their own notifications read.

If native Firebase configuration is missing or unavailable, the app continues to work with its in-app inbox. Push delivery is best-effort; the database inbox is authoritative.

## Android Firebase configuration (repeat for each app)

Register four Android apps in the dedicated Ethio Bus Firebase project, using each app's actual Android application ID:
- Passenger: `ethio_bus_passenger`
- Driver: `ethio_bus_driver`
- Operator: `ethio_bus_operator`
- Admin: `ethio_bus_admin`

These IDs are starter identifiers; confirm the final `applicationId` in each generated Android Gradle project before registering. Download the matching `google-services.json` into each app's `android/app/` directory. Apply the Google Services Gradle plugin as described by the current FlutterFire/Firebase Android setup documentation, and ensure the Android manifest contains notification permission support. Do not copy one app's JSON into another app unless the Firebase registration has the matching package name.

Generate platform folders from each app directory when they are not included in the source archive:
`flutter create --platforms=android .`

## Backend prerequisites

- Apply migration `0008_notifications_and_devices`.
- Install `firebase-admin` on the backend and set `FIREBASE_SERVICE_ACCOUNT_JSON` as a backend-only secret.
- Never place service-account JSON in a Flutter app, source control, or public CI logs.
- Deploy the backend routes before testing registration.

## Verification checklist

- Sign in to each app and confirm a device registration row is created for that authenticated user.
- Sign out and confirm the device token is unregistered.
- Rotate/reinstall the app token and confirm it is re-registered.
- Create a test notification for that user and confirm it appears in the inbox.
- Test foreground, background and terminated-state push delivery on physical Android devices.
- Verify that one user's notification cannot be read by another user.

The source archive does not include generated Android Gradle projects or Firebase configuration files. No physical-device push delivery is claimed until the checklist above is completed.
