# Signed ticket lifecycle

## Issuance

1. A passenger booking starts as `pending`; this is only a temporary seat hold.
2. For manual bank transfer, an authorized Operator/Admin verifies the transfer reference and exact amount against the receiving bank statement; approval changes the payment to `succeeded`.
3. For wallet payment, the backend atomically posts balanced immutable ledger entries, debits the passenger wallet, and confirms the booking.
4. Only a verified bank transfer approval or successful wallet debit for a valid pending booking changes the booking to `confirmed` and creates a signed ticket in the same database transaction.
5. The existing unique constraint on `tickets.booking_id` ensures at most one ticket per booking. Repeated verified events reuse the existing ticket.
6. Passengers can generate and share a PDF booking receipt from the issued ticket. The receipt includes booking, route, seat, payment method/reference, amount and the signed boarding QR. It is not accepted as payment evidence; payment verification remains server-side.
7. Unverified, rejected, expired, or late payment submissions do not create a ticket or a payment receipt.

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
