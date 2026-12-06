# Payment integration status

## Mounted API

The v1 router mounts the provider-neutral payment router using the existing
`get_session` database dependency and `require_roles("passenger")` authorization.
Passenger identity is taken from the verified database-backed principal, not request
body fields or user-editable JWT metadata.

- `POST /api/v1/bookings/{booking_id}/payments`
- `GET /api/v1/payments/{payment_id}`
- `POST /api/v1/payments/webhooks/{provider}`

## Fail-closed defaults

`PaymentProviderRegistry()` is empty. No payment provider can be used until a reviewed
adapter is registered and an expected merchant account ID is configured on the server.
Webhook processing rejects transactions when the expected merchant account is missing
or does not match the server-to-server transaction lookup.

## Database migration 0004

The migration adds payment idempotency and checkout fields, enforces one open attempt
per booking, and creates a backend-only webhook event table. It is included but not
applied. Before applying it, inspect the dedicated Ethio Bus Supabase project's actual
migration history and payment data, and resolve duplicate open attempts if present.

## Known limitations

- No provider adapter or credentials are configured.
- No real payment can be collected.
- A verified late success is flagged for refund review; automated refunds are not built.
- Signed ticket issuance is implemented, but requires a strong server-side
  `TICKET_SIGNING_SECRET` and a verified provider adapter before it can execute.
- Ticket scanning, replay prevention, and driver/operator scanner authorization are not built.
- Database integration and concurrency tests against a staging database are still required.
