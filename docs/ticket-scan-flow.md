# Driver and Operator Ticket Scanning

## Endpoint

`POST /api/v1/tickets/scan`

Requires a valid Supabase bearer token, an active account, and a database-backed `driver` or `operator` role. The request body contains `qr_payload` and an optional `device_id`.

## Authorization

- A driver may scan only a ticket for a trip assigned to that driver's user ID.
- An operator may scan only a ticket for a vehicle linked to an operator organization owned by that user.
- An active role alone does not grant access to unrelated trips.

## Validation sequence

1. Require a configured ticket signing secret of at least 32 bytes.
2. Verify the HMAC-SHA256 signature and required QR claims.
3. Lock the ticket and booking rows.
4. Match the submitted payload to the exact stored ticket payload.
5. Check trip assignment, ticket revocation, confirmed booking, and trip state (`boarding` or `in_progress`).
6. Insert an immutable scan outcome (`accepted`, `duplicate`, or `rejected`) and audit accepted boarding.
7. Commit before returning the result.

The ticket row lock serializes scans for the same ticket. Migration `0005_ticket_scan_hardening.sql` adds a partial unique index so the database independently prevents more than one accepted scan per ticket.

## Response outcomes

- `accepted`: first valid boarding scan.
- `duplicate`: ticket already accepted previously.
- `rejected`: ticket is revoked, booking is not confirmed, or trip is not boarding/in progress.
- HTTP 400: malformed or invalid QR signature/payload.
- HTTP 403: caller is not assigned to the trip.
- HTTP 404: ticket not found.
- HTTP 503: signing or database service unavailable.

## Client responsibilities

The Flutter Driver and Operator apps should scan QR content locally and submit the exact string to the API. Do not decide ticket validity offline. Show the server's result clearly, cache no approval state, and avoid exposing passenger personal data on the scan screen.

## Operational prerequisites

Set `TICKET_SIGNING_SECRET` only in the backend host's server-side environment. Generate a cryptographically random secret of at least 32 bytes. Never bundle it in Flutter, Firebase, or a public repository. The API must be deployed with the same secret used when issuing tickets.
