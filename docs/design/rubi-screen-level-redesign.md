# Rubi Bus Ride — Screen-Level UI/UX Redesign Handoff

Status: staging design specification; implementation and QA are pending.
Target branch: design/rubi-international-ui-ux
Related PR: #140
Platform: Android (Flutter), unified app, four role workspaces.
Product rule: preserve all existing business logic, authentication, role checks, APIs, localization, GPS, payments, ticketing and OpenStreetMap integrations.

## 1. Design goals

- Make the next action obvious within the first screen.
- Reduce form friction for intercity journeys.
- Keep operational information scannable under poor network conditions.
- Maintain one coherent Rubi brand with clear workspace identity.
- Never imply that a booking or payment succeeded until the backend confirms it.

## 2. Global visual system

Use the Material 3 theme foundation in PR #140. Preserve the approved Rubi full-brand image unchanged.

| Token | Value |
|---|---|
| Passenger accent | #C62845 |
| Driver accent | #2463C5 |
| Operator accent | #16834A |
| Admin accent | #7042A5 |
| App background | #F8F6F7 |
| Surface | #FFFFFF |
| Primary text | #423436 |
| Secondary text | #83676C |
| Border | #E0D7D9 |
| Success | #12883E |
| Warning | #B45309 |
| Error | #DC2626 |
| Info | #2563EB |

Typography: Roboto with Android Ethiopic fallback; body 16sp, supporting text at least 13sp, headings 20–28sp. Use 4dp spacing increments, 16dp card radius, 12dp input/button radius, and 48dp minimum interactive height/width. Respect system font scaling, system light/dark mode, and safe areas.

## 3. Unified workspace chooser

### Layout
1. Approved Rubi brand asset and app title.
2. Localized greeting and signed-in account summary (mask sensitive phone details).
3. Four role cards with role icon, localized title, short task-oriented subtitle and chevron. Use a compact two-column grid when each card can retain readable labels and at least 48dp touch targets; switch to a single-column list on narrow layouts or when larger text scaling would compress the cards.
4. Show only roles permitted by the authenticated account. Do not treat hiding a card as an authorization check; enforce access in the existing routing/auth layer.
5. Language control remains reachable without entering a workspace.
6. Profile/sign-out entry remains visible and clearly labelled.

### Interaction
- Selecting a card opens the existing route for that authorized workspace.
- Disabled/loading state prevents duplicate navigation.
- If no workspace is assigned, show a clear contact-support explanation and sign-out action.
- If role lookup fails, show retry; do not silently show all workspaces.

## 4. Passenger workspace

### Home / trip search
- Top app bar: greeting, profile, notification indicator.
- Search card: From city, To city, swap control, departure date, passenger count.
- Use existing city/town catalogue and route search; autocomplete must be keyboard accessible and support localized place names.
- Primary CTA: “Find a trip”.
- Secondary entry: “Shared ride”.
- Below search: upcoming booking/ticket summary and recent destinations only when real data exists.
- Avoid fabricated availability, prices, ratings or vehicle images.

### Search results
- Show route/date context and editable search summary.
- Each result: operator, departure/arrival, origin/destination, available seats, fare and service details when supplied by backend.
- Clear sort/filter affordances; preserve selected filters when returning from details.
- Empty state: explain no matching trips and offer edit-search action.
- Loading state: skeleton cards; error state: retry and retain search criteria.
- Capacity and price are server-authoritative.

### Trip details and booking
- Show itinerary, operator/vehicle information, fare breakdown, seat availability and cancellation/payment terms when available.
- Booking CTA clearly states the next action.
- Prevent duplicate submissions and show pending confirmation while server request is in flight.
- Confirmation/ticket appears only after server success; include booking reference, trip details and QR/barcode only if supported by the existing ticket implementation.
- Failed booking must preserve search context and explain whether a seat was not reserved.

### Wallet and payment
- Separate available balance from pending deposits.
- Bank transfer form explains required reference information and privacy: retain only the last four digits of sender account details where applicable.
- Receipt upload/submission status must be explicit: pending review, approved, rejected, or failed.
- Never show funds as available before operator/backend approval.
- Booking receipt is generated from confirmed transaction data.

## 5. Driver workspace

### Today dashboard
- Primary card: assigned trip, departure, route, vehicle and passenger count.
- Primary action changes according to backend trip state: review assignment, start trip, resume trip, or complete trip.
- Requests and shared-ride offers appear in separate sections with clear accept/reject controls.
- Show capacity remaining and prevent accepting beyond available seats.

### GPS / trip progress
- Large, clearly labelled location-sharing control with permission state.
- Explain why location is needed before requesting Android permission.
- Distinguish permission denied, GPS disabled, location unavailable, network offline and sharing active.
- Never require manual coordinate entry as the normal workflow.
- Show last updated time and stale-location warning.
- Preserve OpenStreetMap integration and current GPS backend contract.

## 6. Operator workspace

### Operations overview
- Today’s departures, vehicles in service, unassigned trips and pending bank-transfer reviews.
- Use compact KPI cards only when values come from live backend data.
- Prioritize exceptions requiring action.

### Schedule and fleet
- Filter by date, route and trip status.
- Trip row shows departure, route, vehicle, driver, capacity and assignment state.
- Create/edit forms use existing validation and API fields.
- Confirm destructive or irreversible actions; do not silently discard edits.

### Payment review
- Tabs/filters for pending, approved and rejected submissions.
- Detail view shows submitted reference, amount, receiving account and evidence already supported by the app.
- Approve/reject requires an explicit action and records a server-confirmed result.
- Do not expose full sender account numbers; show only permitted last-four detail.

## 7. Admin workspace

### Overview
- Live platform metrics, operational alerts and recent audit events.
- Each metric must show a useful time range and loading/error state.
- Avoid decorative charts without meaningful data.

### Users and permissions
- Search/filter users, inspect role and status, and use explicit confirmation for role/status changes.
- Preserve backend authorization; UI visibility is not security.

### Locations and routes
- Region → zone → city/town hierarchy with search and localized labels.
- Handle empty, loading, duplicate and unavailable location lists.
- Do not hardcode a partial Ethiopian city list when the backend catalogue is authoritative.

### Reports and audit
- Filter by date and event type.
- Keep actor, action, timestamp and target readable.
- Respect existing admin-only data access.

## 8. Navigation

Passenger: Home · Search · My trips · Wallet · Profile
Driver: Today · GPS · Requests · Trips · Profile
Operator: Overview · Schedule · Fleet · Payments · Profile
Admin: Overview · Users · Locations · Operations · Reports

Use the existing router and preserve deep links/back-stack behavior. A bottom navigation bar should not exceed five destinations; secondary settings belong under Profile/More.

## 9. Localization and accessibility

- Validate all six languages: English, Amharic, Afaan Oromoo, Tigrinya, Somali and Afar/Qafar.
- Avoid concatenating translated fragments; use complete localized phrases.
- Allow text wrapping and right-to-left layout where the locale requires it.
- Test Ethiopic glyph fallback, line height, date/number formatting and long translated labels.
- Every icon-only control needs a semantic label.
- Maintain at least 48dp touch targets, visible focus, adequate contrast, and screen-reader order.
- Do not use color alone to communicate status.

## 10. Required UI states on every data-driven screen

- Initial/loading and refresh.
- Populated/normal.
- Empty with a next step.
- Offline/stale data.
- Recoverable error with retry.
- Permission denied where relevant.
- Submission pending (duplicate taps disabled).
- Server-confirmed success.
- Server-rejected/validation failure with retained user input.

## 11. Implementation and QA sequence

1. Unified workspace chooser and navigation polish.
2. Passenger home, city autocomplete and trip search.
3. Passenger result/detail/booking/ticket and wallet states.
4. Driver today, requests and GPS permission/sharing states.
5. Operator overview, schedule/fleet and payment review.
6. Admin overview, users, locations and reports.
7. Regression: auth/roles, six languages, Ethiopic rendering, booking capacity, shared rides, GPS, bank-transfer review, wallet, receipts, tickets and OSM.
8. Android 15 physical-device validation on the existing Samsung Galaxy A05 installation, preserving package identity, signing continuity and app data.

## 12. Release guardrails

This document and all follow-up implementation remain staging-only. Do not merge PR #140, publish/tag a release, modify production services, change production secrets, uninstall/replace the physically validated app, or clear app data without separate explicit approval. Build and install a new APK only after code changes pass CI, package/signing checks and a staged physical-device validation plan.
