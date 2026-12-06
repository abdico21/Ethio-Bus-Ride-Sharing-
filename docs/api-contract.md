# Mounted payment API contract

## `POST /api/v1/bookings/{booking_id}/payments`

Headers:
- `Authorization: Bearer <Supabase access token>`
- `Idempotency-Key: <8–128 chars>`

Body:
```json
{
  "provider": "telebirr"
}
```

The request intentionally has no `amount`, `currency`, `payer_user_id`, `provider_reference`, `checkout_url`, or `status` fields.

Expected behavior:
- `201` when a new attempt is safely created by a configured adapter.
- `503 payment_provider_not_configured` in the current default configuration (provider registry is empty).
- `200` for an exact idempotent replay.
- `403` if the booking belongs to another passenger.
- `409` if the booking is not payable, the hold expired, or the idempotency key is reused inconsistently.
- `503 payment_provider_not_configured` while no approved provider adapter is configured.

## `POST /api/v1/payments/webhooks/{provider}`

- Public provider callback endpoint; no passenger JWT expected.
- Verify signature on raw body before parsing.
- Require provider event ID and transaction reference.
- Persist the event once; duplicate event IDs return an idempotent acknowledgement.
- Verify transaction details server-to-server before any success transition.
- Return a generic acknowledgement; do not disclose passenger or booking data.

## `GET /api/v1/payments/{payment_id}`

- Authenticated and scoped to the payer in this initial router. Operator/admin read access can be added through a separately tested role-aware policy.
- Returns only safe fields: payment ID, booking ID, provider, status, amount, currency, provider reference, checkout URL, expiry, and created/updated timestamps.
- Never returns secret keys, callback signatures, raw provider payloads, or internal failure traces.


## Live trip tracking (migration 0007)

- `POST /api/v1/crew/driver/trips/{trip_id}/location` — assigned driver reports a GPS point while trip status is `boarding` or `in_progress`. `captured_at` must be timezone-aware and within the accepted freshness window.
- `GET /api/v1/crew/passenger/bookings/{booking_id}/tracking` — only the passenger who owns a confirmed booking can retrieve its trip's latest point.
- `GET /api/v1/crew/operator/trips/{trip_id}/location` — only the owner of the operator linked to the trip's vehicle can retrieve the latest point.

The API returns the existing scheduled `arrival_estimate_at`, not a live traffic-derived ETA. Apply `20261205090000_0007_trip_location_tracking.sql` before deployment.


### Safety incident escalation

- `POST /api/v1/incidents` — passenger or assigned driver reports an incident. Active administrators, the trip's owning operator, and the assigned driver (when different from the reporter) receive durable inbox notifications; FCM is best-effort.
- `GET /api/v1/incidents/operator` — operator reads incidents for trips using vehicles owned by that operator account.
- `PATCH /api/v1/incidents/{incident_id}/acknowledge` — owning operator acknowledges an open incident; ownership is enforced server-side and the reporter is notified.
- `PATCH /api/v1/incidents/{incident_id}/status` — administrator acknowledges or resolves; resolution requires a note and notifies the reporter and owning operator.
