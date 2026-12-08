# Payment integration readiness (staging)

This document records the safe implementation boundary for the Ethio Bus Ride-Sharing payment module. It does not enable live payments and does not contain credentials.

## Current backend behavior

- Payment routes are mounted under `/api/v1`.
- The provider registry is intentionally empty by default.
- `GET /payments/providers` therefore reports no enabled providers.
- Checkout requests for an unregistered provider fail closed with HTTP 503.
- A payment is fulfilled only after a provider adapter verifies the webhook and performs a server-to-server transaction lookup, including merchant account, amount, currency, and provider-reference checks.
- A verified successful payment may confirm a still-valid pending booking and issue its signed QR ticket. A late success is recorded for refund review and does not issue a ticket.

Do not remove these controls to make a demo appear successful.

## Provider readiness

| Method | Staging implementation path | Enablement gate |
|---|---|---|
| Chapa hosted checkout | Backend adapter calls `POST https://api.chapa.global/v2/payments/hosted`, stores the returned checkout URL/reference, verifies via `GET /v2/payments/{reference}/verify`, and authenticates raw-body webhooks | Chapa test merchant account, test private key, configured webhook secret/auth mode, verified merchant identity, and confirmed ETB amount-unit mapping |
| Direct Telebirr | Backend adapter follows Ethio telecom's merchant C2B flow: obtain fabric token, create prepaid order, return payment handoff data, accept callback, then query the order server-to-server | Telebirr developer-portal merchant registration, test credentials/short code/app ID, callback details, and approved production credentials before live mode |
| Telebirr via Chapa | Use Chapa hosted checkout with `preferred_payment_methods: ["telebirr"]` | Same Chapa gate; confirm Telebirr is enabled for the merchant in Chapa's payment-method list |
| Bank transfer | Create a pending/manual-review payment instruction and reconciliation queue; never infer payment from a screenshot or customer-entered reference | Approved receiving bank account, finance operator workflow, reconciliation policy, and audit trail |
| Awash Bank Pro | Do not implement a guessed API | Confirm the exact product name, merchant/corporate API availability, integration guide, test access, and settlement/reconciliation rules |
| CBE Wallet / CBE Birr | Do not implement a guessed API | Confirm whether the requested product is CBE Birr, and obtain official merchant API documentation and test credentials |

## Required engineering checks before enabling a provider

1. Confirm the provider's amount units and currency rules against the database's `amount_minor` representation. Chapa API v2 documents amounts in integer cents; its example uses `10000` for ETB 100. Do not assume that this is the same unit currently stored for every booking.
2. Generate a stable provider idempotency key from the persisted payment attempt ID. Retries must reuse it.
3. Verify webhook signatures against the exact raw request bytes before parsing JSON, using constant-time comparison.
4. Treat webhook delivery as a signal only. Query the provider API and compare status, merchant account, provider reference, amount, and currency with the stored payment.
5. Make event processing and booking/ticket fulfillment idempotent. Handle duplicate and out-of-order events.
6. Keep all private keys, webhook secrets, merchant credentials, and service-account data in Render's backend secret store. Never place them in Flutter apps, source control, logs, or chat.
7. Keep test and live credentials separate. Do not enable live mode until merchant onboarding and end-to-end reconciliation tests pass.
8. Add adapter contract tests and provider-specific mocked HTTP tests before registering an adapter in `backend/app/api/v1/router.py`.

## Official integration references

- Chapa API overview: https://docs.chapa.global/docs/v2
- Chapa hosted checkout: https://docs.chapa.global/docs/v2/integrations/accept-payment
- Chapa webhook security and delivery: https://docs.chapa.global/docs/v2/integrations/webhooks
- Chapa quick start and test/live guidance: https://docs.chapa.global/docs/v2/getting-started
- Ethio telecom Telebirr developer portal: https://developer.ethiotelecom.et/user/product
- Telebirr C2B web payment guide: https://developer.ethiotelecom.et/docs/H5%20C2B%20Web%20Payment%20Integration%20Quick%20Guide/Introduction

## Current status

No provider adapter is registered, no merchant credentials have been configured, and no live payment is enabled. This is intentional until the gates above are met.
