# Payment lifecycle and security rules

## State flow

1. Passenger creates a booking. The backend derives `amount_minor` and `currency` from the scheduled trip; the client cannot submit or override either value.
2. Passenger requests a payment attempt with an `Idempotency-Key` and a provider code. Backend authenticates the passenger, locks the booking row, verifies ownership and `pending` status, and checks the booking hold has not expired.
3. Backend creates or replays one `payments` row for `(payer_user_id, idempotency_key)`. It copies the amount and currency from the booking. It must not trust a client amount, currency, payer ID, provider reference, or success flag.
4. A provider adapter creates a checkout session. The current registry contains no adapters, so the endpoint returns `503 payment_provider_not_configured` rather than fabricating a checkout URL. A configured adapter must be explicitly registered with its expected merchant account ID.
5. Provider sends a callback. The backend verifies the provider signature using the raw request body and secret held only in server environment variables. It then queries the provider's server API when supported to confirm reference, amount, currency, merchant account, and final status.
6. Only a verified successful event may atomically set the payment to `succeeded`, booking to `confirmed`, and issue one signed ticket. The ticket insert is part of the same database transaction; a missing/weak `TICKET_SIGNING_SECRET` fails the transaction rather than creating an unsigned ticket.

## Required invariants

- Never expose Supabase service-role credentials or provider secrets in Flutter, logs, source control, or responses.
- Never provide a public endpoint that accepts `status=succeeded` from a client.
- Callback processing is idempotent using `(provider, provider_event_id)` and a locked payment/booking row.
- Reject callbacks whose amount, currency, merchant, provider reference, or booking association do not match the stored attempt.
- A late success after cancellation/expiry must enter reconciliation/refund handling; it must not silently issue a ticket.
- Do not decrement or increment a wallet balance directly. If wallet support is later added, use balanced immutable ledger journals.
- Keep provider-specific raw payloads out of logs. Store only a SHA-256 digest and minimal safe metadata.
- Verify webhook signatures against the exact raw bytes before parsing JSON.

## Initial provider strategy

Use a provider-neutral adapter protocol (`create_checkout`, `verify_callback`, `lookup_transaction`) with no-op/unconfigured implementations. Add Telebirr only after the business has an approved merchant account, official integration documentation, callback configuration, and test credentials. Until then, no real-money processing is enabled.

## Operational controls

- Reconcile initiated/pending payments against the provider on a scheduled job.
- Alert on duplicate callbacks, mismatched amounts, repeated failures, and late success.
- Keep an auditable state-transition log.
- Add rate limits and request-size limits to webhook routes.
- Require TLS and rotate provider secrets through hosting environment settings.
