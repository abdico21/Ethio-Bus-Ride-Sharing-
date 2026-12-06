# Signed ticket lifecycle

## Issuance

1. A passenger booking starts as `pending`; this is only a temporary seat hold.
2. The payment webhook must pass provider signature verification and a server-to-server transaction lookup.
3. The backend compares provider reference, configured merchant account, amount, and currency with the stored payment attempt.
4. Only a successful payment for a still-valid pending booking changes the booking to `confirmed` and creates a ticket in the same database transaction.
5. The existing unique constraint on `tickets.booking_id` ensures at most one ticket per booking. Repeated verified events reuse the existing ticket.
6. Late payment success is recorded for reconciliation/refund review and does not create a ticket.

## QR format

The QR payload is compact JSON with:
- `claims.v`: payload version (`1`)
- `claims.booking_id`: booking UUID
- `claims.ticket_code`: opaque public ticket code
- `claims.issued_at`: UTC issue timestamp
- `signature`: HMAC-SHA256 hex digest over canonical JSON claims

The HMAC key comes from the backend-only `TICKET_SIGNING_SECRET` setting and must be at least 32 bytes. Never put this secret in Flutter, source control, a QR payload, or API responses. The passenger API returns the signed QR payload so the app can render it as a QR image.

## Passenger endpoints

- `GET /api/v1/tickets/me` — list only the signed-in passenger's tickets.
- `GET /api/v1/tickets/{ticket_id}` — retrieve one ticket only if its booking belongs to the signed-in passenger.

## Not yet implemented

The QR scanner API must authenticate active drivers/operators, verify the HMAC in constant time, check `revoked_at`, verify the trip and ticket status, and atomically record a scan so a ticket cannot be accepted twice. Until that exists, a QR code is a signed ticket credential, not proof that boarding validation has occurred.
