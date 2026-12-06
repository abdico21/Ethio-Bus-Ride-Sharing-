# Notifications and Firebase Cloud Messaging

## Included

- `notification_devices` stores FCM tokens owned by authenticated users.
- `notifications` is the durable in-app inbox; booking hold creation/cancellation and driver trip-state changes write inbox events in the same database transaction as the business action.
- `GET /api/v1/notifications` lists only the signed-in user's notifications.
- `PATCH /api/v1/notifications/{id}/read` marks only an owned notification as read.
- `POST /api/v1/notifications/devices` registers or transfers a token to the currently authenticated user.
- `DELETE /api/v1/notifications/devices?token=...` removes only the current user's token.
- All four Flutter apps (Passenger, Driver, Operator, Admin) register their authenticated FCM device token, refresh rotated tokens, unregister on sign-out, and expose an in-app notification inbox.
- Native Firebase setup is optional during development; the durable in-app inbox remains available without FCM.

## Enable FCM delivery

1. Register four Android applications in the dedicated Firebase project, matching each app's generated Android `applicationId`.
2. Add each matching `google-services.json` to that app's `android/app/` directory and configure the Gradle Google Services plugin according to the FlutterFire setup guide.
3. Configure Android notification channel/manifest defaults and test foreground/background delivery on a physical device.
4. Store the Firebase service-account JSON as the backend host secret `FIREBASE_SERVICE_ACCOUNT_JSON`. Never commit it, place it in Flutter assets, or send it to the app.
5. Deploy the backend with `firebase-admin` installed. If the secret is absent, FCM sending is disabled while the database inbox continues to work.
6. Apply migration `0008_notifications_and_devices` before deploying the notification endpoints.

## API examples

- `GET /api/v1/notifications?unread_only=true`
- `POST /api/v1/notifications/devices` with `{ "token": "FCM_DEVICE_TOKEN", "platform": "android" }`
- `PATCH /api/v1/notifications/{notification_id}/read`
- `DELETE /api/v1/notifications/devices?token=FCM_DEVICE_TOKEN`

The backend uses the Supabase-authenticated user's ID for ownership. Client-supplied user IDs are not accepted. Device tokens are sensitive identifiers; do not log them. Push delivery is best-effort; the database inbox is authoritative. The current Firebase send path logs aggregate failures but does not yet prune invalid FCM tokens automatically.

## Event coverage and limitations

Current events: pending booking hold created, pending booking cancelled, and confirmed passengers notified when the driver advances trip status to boarding, in-progress, or completed. Payment provider callbacks, schedule reminders, driver assignment, and arrival/geofence alerts are not yet connected. A successful booking hold is not a paid ticket.


For complete per-app Android setup and verification, see [firebase-all-apps.md](firebase-all-apps.md).
