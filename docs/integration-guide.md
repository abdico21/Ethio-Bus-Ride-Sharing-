# Integrate the payment router into Ethio Bus FastAPI

This guide documents the payment module now mounted in the updated Ethio Bus starter repository. It reuses the existing JWT, passenger-role, and database-session dependencies.

## 1. Current router wiring

`backend/app/api/v1/router.py` constructs and mounts the payment router with the existing `get_session` database dependency, `require_roles("passenger")` authorization dependency, and database-backed `user_id` principal. The provider registry is empty by default. Do not replace the existing JWT verifier or role checks.

## 3. Routes added

- `POST /api/v1/bookings/{booking_id}/payments`
- `GET /api/v1/payments/{payment_id}`
- `POST /api/v1/payments/webhooks/{provider}`

The payment request accepts only a provider code and an `Idempotency-Key` header. Amount, currency, payer, and booking ownership are obtained from the database.

## 4. Provider adapter requirements

No adapter ships enabled. A real adapter must:

- Generate checkout sessions idempotently using the stable payment UUID supplied by the backend.
- Accept only HTTPS checkout URLs.
- Verify webhook signatures against the exact raw request bytes before parsing.
- Fetch the transaction server-to-server and verify reference, final status, amount, currency, and the configured merchant account.
- Never log API secrets, signatures, or raw provider payloads.

The API also compares the returned `merchant_account_id` against the provider-specific expected merchant account held in the server-side registry. The expected ID must be configured before enabling that adapter; a missing or mismatched ID fails closed.

## 5. Payment success and tickets

A verified success changes the payment to `succeeded`, confirms a still-valid pending booking, and creates one signed ticket in the same database transaction. The ticket uses the existing unique `tickets.booking_id` constraint for idempotency and an HMAC-SHA256 QR payload. `TICKET_SIGNING_SECRET` must be configured server-side and contain at least 32 bytes. A late success is recorded as succeeded, its expired pending booking is cancelled, and the webhook event is flagged `late_success_refund_review_required`; it does **not** issue a ticket.

Passenger ticket endpoints:
- `GET /api/v1/tickets/me`
- `GET /api/v1/tickets/{ticket_id}` (owner-only)

QR scanning/verification, duplicate-scan prevention, and driver/operator scanner authorization remain unimplemented. A QR signature alone does not prevent replay; the scanner must consult live ticket state and record each scan.

## 6. Apply and verify the database migration

Migration 0004 has been applied to the dedicated Ethio Bus Supabase project after verifying the migration history and confirming there were no payment or booking rows and no duplicate open attempts. The live migration list and new columns/indexes/table/RLS/grants were verified after application. Do not apply it to WiseSell AI or another project.

The migration keeps client writes to `payments` revoked and enables RLS on the webhook-event table. It does not grant `anon` or `authenticated` access to webhook events. Supabase's current platform defaults no longer automatically expose new public tables through the Data API, but that is not a substitute for RLS and explicit privilege control.

## 7. Required integration tests before deployment

- Ownership: one passenger cannot initiate or read another passenger's payment.
- Amount/currency: client-supplied extras cannot influence the server-derived trip fare.
- Retry: repeated same key returns the same attempt; reused key with different booking/provider returns 409.
- Concurrency: only one open payment attempt exists per booking.
- Webhook: invalid signature, wrong merchant, wrong reference, wrong amount, and wrong currency never confirm a booking.
- Replay: duplicate provider event IDs do not repeat state transitions.
- Late success: payment fact is retained, booking remains/cycles to cancelled, and no ticket is issued.
- Failure: provider timeout and server restart can safely retry with the same payment UUID.

These tests require a real PostgreSQL/Supabase staging database and a provider sandbox adapter. The current local tests do not substitute for those integration tests.
