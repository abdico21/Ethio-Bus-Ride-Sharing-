# System Architecture

## Applications
1. Passenger Flutter app: discovery, ride requests, bus search, reservations, tickets.
2. Driver Flutter app: identity/vehicle verification, availability, ride lifecycle, location.
3. Operator Flutter app: fleet, routes, schedules, seat inventory, boarding validation.
4. Admin Flutter Web: moderation, approvals, operational and financial oversight.

All clients use a versioned FastAPI API. Clients must not access privileged database
credentials. Supabase Auth issues user tokens; FastAPI validates tokens and enforces
resource-level authorization.

## Backend modules
- identity and profiles
- operators, drivers, vehicles
- geography, routes, stops
- shared rides and matching
- scheduled bus trips and seat inventory
- bookings and cancellations
- payments and reconciliation
- immutable wallet ledger
- signed QR tickets and scan records
- tracking and notifications
- reviews, disputes, audit and analytics

## Critical consistency rules
- Reserve seats in a database transaction with a uniqueness/locking strategy.
- Make booking and payment endpoints idempotent.
- Confirm payments only from verified server-side provider callbacks or reconciliation.
- Never trust a QR payload alone: verify signature, ticket state, trip, and scan policy.
- Keep a double-entry, append-only wallet ledger; do not let clients set balances.
- Store all timestamps in UTC; render local time in the client.
- Apply RLS to every exposed table and test cross-account access.

## Free-tier constraints
Free hosting can sleep, impose quotas, or change terms. Public OpenStreetMap tile
and routing endpoints are not unlimited production infrastructure. Add monitoring,
backup/export procedures, quota alerts, and a migration path before public launch.

## Passenger booking transaction

The booking API accepts a trip and seat identifier only. It derives fare and currency from `bus_trips`, locks the matching `trip_seats` row with `SELECT ... FOR UPDATE`, cancels stale pending holds for that seat after ten minutes, then inserts a pending booking. PostgreSQL's `(passenger_user_id, idempotency_key)` uniqueness and partial unique index on live `(trip_id, seat_id)` reservations provide final race protection. The API returns HTTP 409 for an already-held seat or a conflicting idempotency key. Payment callbacks must later transition booking state only after provider-side signature and amount verification; ticket issuance must occur only after verified payment.
