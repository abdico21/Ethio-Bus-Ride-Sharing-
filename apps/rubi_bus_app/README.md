# ሩቢ ባስ ራይድ / Rubi Bus Ride-Sharing

A single Flutter Android installation that opens the existing Passenger, Driver,
Operator, and Admin applications as four role-specific workspaces.

## Architecture

- This app is the unified launcher and session owner.
- The four existing Flutter apps are consumed as local path packages; their role
  screens and feature flows remain the source of truth.
- All workspaces share the same Supabase Auth session on the device.
- After sign-in, the launcher reads `GET /api/v1/users/me` and displays only
  the workspaces returned in the account's server-assigned `roles`.
- Before sign-in, a user can choose a workspace and use that workspace's existing
  sign-in flow. The selected workspace then verifies its role before showing its
  protected features.
- The backend remains authoritative. Hiding a workspace in the UI is not an
  authorization control; every protected API call must continue to enforce roles.
- Language selection is saved to the existing `app_locale` preference key and
  supports English, Amharic, Afaan Oromoo, Tigrinya, Somali, and Afar.
- The app uses only the existing staging API and Supabase project by default.
  No production endpoint, credentials, or database migration is introduced.

## Android identity

- Application ID: `et.ethiobus.staging.rubi_bus_ride`
- Display name: `ሩቢ ባስ ራይድ`
- The generated Android manifest includes the existing Passenger, Driver, and
  Operator Supabase callback URI schemes so those sign-in flows can return to
  this single app installation.

## Local validation

From this directory:

```bash
for app in ../passenger_app ../driver_app ../operator_app ../admin_app; do
  (cd "$app" && flutter gen-l10n)
done
flutter pub get
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub
flutter create --platforms=android --org et.ethiobus.staging --project-name rubi_bus_ride .
python3 ../../.github/scripts/patch_rubi_android_app.py android/app/src/main/AndroidManifest.xml
flutter build apk --debug
```

Build a staging APK with the staging public Supabase anon JWT supplied through
`--dart-define=SUPABASE_ANON_KEY=...`. Never embed a service-role key or other
privileged secret in an Android application.

## Rollout

This is an additive staging app. Keep the four standalone APKs available until
the unified app passes CI, Android 15 emulator installation, and physical-device
acceptance tests. No production release or automatic publication is part of this
pull request.
