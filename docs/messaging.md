# Passenger and driver trip messaging

## Scope

Messages are attached to an individual booking. The only participants are:

- The passenger who owns the booking.
- The driver assigned to the booking's trip.

A driver can message passengers on their assigned trip. Operators and administrators do not gain access to private message content through these endpoints.

## API

- `GET /api/v1/messages/bookings/{booking_id}` returns the latest messages for a conversation and marks incoming messages as read.
- `POST /api/v1/messages/bookings/{booking_id}` sends `{ "body": "..." }`.

Both endpoints require an active authenticated passenger or driver account. The backend derives the sender from the verified Supabase session; no sender or recipient ID is accepted from the client.

## Guardrails

- Conversation lookup is scoped to a confirmed/completed booking and its assigned driver.
- Sending is permitted only while the booking is confirmed and the trip is scheduled, boarding, or in progress.
- Unknown or unauthorized booking IDs return 404 to avoid disclosing another user's booking.
- Message body is trimmed and limited to 2,000 characters.
- A sender is limited to 20 messages per minute.
- New messages create a durable inbox notification for the other participant; Firebase push is best-effort.
- The `booking_messages` table has RLS enabled and direct `anon`/`authenticated` table privileges revoked. Reads and writes go through the FastAPI authorization checks.

## Flutter clients

- Passenger: confirmed booking cards provide **Message driver**.
- Driver: each assigned-trip passenger manifest entry provides **Message passenger**.
- Both clients refresh an open conversation approximately every eight seconds and can also refresh manually.

## Deployment

Apply migration `0009_booking_messages` after migrations `0001`–`0008`, then deploy the backend. Firebase push remains optional; the in-app notification inbox remains the durable notification channel. This implementation is not end-to-end encrypted and should not be used to exchange passwords, OTPs, payment codes, or sensitive personal information.
