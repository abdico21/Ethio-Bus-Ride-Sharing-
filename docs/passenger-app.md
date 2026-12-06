# Passenger app stage

The Flutter passenger source lives in `apps/passenger_app/`.

## Implemented user flows

- Supabase email/password sign-in and account creation.
- City list and origin/destination trip search.
- Upcoming trip cards with departure, vehicle, capacity, and fare.
- Seat availability view. Confirmed bookings and pending holds younger than ten minutes are unavailable.
- Seat reservation through `POST /api/v1/bookings`, with a stable idempotency key retained for retries of the same selected seat.
- Passenger booking history through `GET /api/v1/bookings/me`, including expired-hold visibility.
- Cancellation of the passenger's own unpaid pending hold through `POST /api/v1/bookings/{booking_id}/cancel`; confirmed or payment-in-progress bookings are rejected.
- Payment availability notice based on the server-registered provider allow-list.
- QR ticket list/display through `GET /api/v1/tickets/me`.

## API additions in this stage

- `GET /api/v1/payments/providers`: authenticated passenger endpoint that returns only explicitly registered payment adapters and a `payments_enabled` flag. The current registry remains empty, so the app correctly shows that online payments are unavailable.

- `GET /api/v1/transport/cities`: cities with active route stations.
- `GET /api/v1/bookings/trips/{trip_id}/seats`: active seats for an upcoming trip with availability computed by the backend. Only trips on active routes with verified vehicles are returned.

Both endpoints require a signed-in passenger. Booking creation remains protected by the passenger role and database constraints.

## Important payment boundary

A booking is a ten-minute pending seat hold. The current payment provider registry is empty. The app checks this through `GET /api/v1/payments/providers` and does not offer a fake payment action. It does not claim to collect money, confirm bookings, or issue tickets after a seat hold. The Tickets page shows QR tickets only when the backend has actually issued them after verified payment.

## Android setup

The authoring environment did not have Flutter installed. Generate platform files in this directory with:

```bash
flutter create --platforms android .
flutter pub get
flutter analyze
flutter run \\
  --dart-define=SUPABASE_URL=https://dsfgquxloatkaewcrobl.supabase.co \\
  --dart-define=SUPABASE_ANON_KEY=YOUR_ETHIO_BUS_SUPABASE_ANON_OR_PUBLISHABLE_KEY \\
  --dart-define=API_BASE_URL=https://YOUR_ETHIO_BUS_API/api/v1
```

Use only the dedicated Ethio Bus Supabase project. Never put a service-role key in the app. The API URL must point to an actually deployed Ethio Bus backend; no production endpoint is implied by this source archive.

## Verification boundary

Backend unit and route-registration tests are run locally for this stage. Flutter SDK/Dart were not installed in the authoring environment, so `flutter pub get`, `flutter analyze`, Android compilation, emulator testing, and physical-device testing have not been run. The CI workflow includes the new passenger app and can run Flutter analysis after the repository is pushed.
