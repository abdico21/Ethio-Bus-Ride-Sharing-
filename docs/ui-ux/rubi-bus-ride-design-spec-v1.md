# Rubi Bus Ride-Sharing — UI/UX Design Specification v1

**Status:** Approved design baseline  
**Scope:** Passenger, Driver, Operator, Admin  
**Target:** Android mobile, Flutter implementation  
**Environment:** Staging only. No production changes, release tags, publishing, or merges are authorized by this document.

## 1. Design principles

- Preserve the approved Rubi full-brand artwork unchanged wherever the app logo is used.
- Keep the four workspaces visually related while retaining role-specific identity colours.
- Prioritize clarity, low-bandwidth usability, readable Ethiopian-script text, and one-handed Android interaction.
- Preserve existing workflows and backend contracts; do not remove or silently replace working features.
- Support English, Amharic, Afaan Oromoo, Tigrinya, Somali, and Afar/Qafar.
- Continue using OpenStreetMap rather than introducing a paid map dependency.

## 2. Shared design tokens

| Token | Value |
|---|---|
| App background | #F7F8FA |
| Surface | #FFFFFF |
| Primary text | #17212B |
| Secondary text | #667085 |
| Border | #E5E7EB |
| Passenger primary | #C62845 |
| Driver primary | #2463C5 |
| Operator primary | #16834A |
| Admin primary | #7042A5 |
| Card radius | 18dp |
| Button radius | 14dp |
| Minimum touch target | 48dp |
| Typography | Inter / platform Roboto fallback |
| Base spacing | 8dp scale |

Use semantic status colours consistently for success, warning, error, and neutral states. Do not rely on colour alone; pair status colours with text and icons.

## 3. Workspace navigation and screens

### Passenger — red #C62845
Bottom navigation: Home, Trips, Tickets, Wallet, Profile.

1. Home: origin, destination, travel date, passenger count, upcoming booking, shortcuts.
2. Search results: departure/arrival, operator, vehicle, duration, fare, remaining seats.
3. Bus and seat selection: show only currently available seats; prevent stale selections.
4. Booking summary: journey, passenger details, fare breakdown, cancellation/terms information.
5. Payment: Wallet or Bank Transfer; show clear pending/approved/rejected states.
6. Confirmation: issue a ticket and receipt only after the required payment/booking conditions are satisfied.
7. Ticket detail: booking reference, passenger, route, departure, seat, payment state, scannable ticket identifier.
8. Wallet: balance, deposits, transaction history, bank-transfer submission status.
9. Profile and language settings.

### Driver — blue #2463C5
Bottom navigation: Home, Trips, Requests, GPS, Profile.

1. Home: availability, today's trips, active trip, requests, GPS status.
2. Request detail: pickup, destination, time, passenger count, fare; accept or decline.
3. Trips: scheduled, active, completed and cancelled.
4. GPS: permission state, location freshness, sharing state, map and explicit stop-sharing control.
5. Active trip: accepted, en route, arrived, passenger picked up, started, completed.
6. Profile: verification, vehicle assignment, language and account settings.

GPS must use device location after permission is granted; no manual coordinate entry as the normal workflow. Location sharing must be explicit, visible, limited to the relevant trip/session, and stoppable by the driver.

### Operator — green #16834A
Bottom navigation: Overview, Trips, Drivers, Payments, Profile.

1. Overview: departures, active/completed trips, pending bookings, available drivers/vehicles, pending transfers.
2. Route and departure creation/editing: origin, destination, date/time, vehicle, driver, fare and capacity.
3. Departure detail: booking manifest, seat availability and operational status.
4. Driver and vehicle lists: availability, verification, assignment and service status.
5. Bank-transfer review: booking reference, submitted bank, payment reference, amount, submission time and decision history.
6. Reports: trips, bookings, payments and operations.

Payment approval/rejection must be authorized and audited server-side. Rejection should require a reason. Mask sensitive account information; retain only the permitted minimum, such as the last four digits where applicable.

### Admin — purple #7042A5
Bottom navigation: Overview, Users, Locations, Reports, Settings.

1. Overview: users by role, trips, bookings, payment review and system alerts.
2. User management: Passenger, Driver, Operator and Admin accounts, verification, status and permissions.
3. Locations: Ethiopian regions/city administrations, cities and towns; searchable and manageable active/inactive records.
4. Routes and platform oversight: route/location integrity, operational visibility and capacity issues.
5. Reports: bookings, trips, users, payments and operational summaries.
6. Settings: role-protected platform configuration and language options.

## 4. Critical functional and data rules

- Booking capacity and seat availability must be enforced by the backend/database, not only by UI state.
- Prevent duplicate acceptance of a booking through an atomic server-side operation.
- Prevent assigning a driver or vehicle to overlapping/unavailable trips.
- Revalidate seat availability and fare before confirming a booking.
- A payment marked pending must not appear as approved.
- Generate the ticket/receipt from the confirmed booking/payment record; do not ask the passenger to scan their own payment receipt to create a ticket.
- Keep Passenger and Driver trip states synchronized with Operator/Admin oversight.
- GPS must expose permission, disabled, unavailable and stale-location states clearly.
- Location data must not be shared beyond the active, user-enabled session.
- Localized layouts must handle text expansion and Ethiopic-script rendering without clipping.
- All interactive controls must have accessible labels, visible focus/pressed states and at least 48dp touch targets.

## 5. Visual QA and acceptance checklist

- [ ] Approved Rubi logo artwork is used unchanged.
- [ ] Four role colours and shared tokens are applied consistently.
- [ ] All four workspaces retain their role-specific navigation.
- [ ] All six languages render and persist after force-stop/relaunch.
- [ ] Search, booking, seat selection and payment states are legible.
- [ ] Capacity and duplicate-acceptance rules are enforced server-side.
- [ ] Driver GPS permission, live state, stale state and stop-sharing are clear.
- [ ] Operator payment decisions are audited and reflected in Passenger status.
- [ ] Admin location lists are searchable and usable.
- [ ] OpenStreetMap remains the map provider.
- [ ] Existing functionality is regression-tested before replacing any screen.
- [ ] Staging APKs are built and installed on a physical Android device before any release decision.

## 6. Implementation sequence

1. Inspect the actual Flutter source and current route/widget structure before changing code.
2. Map each approved screen to existing routes, providers, API endpoints and permissions.
3. Implement shared tokens and reusable components first.
4. Update Passenger screens, then Driver, Operator and Admin.
5. Preserve backend contracts unless a separately reviewed migration is required.
6. Run formatting, static analysis, unit/widget tests and staging integration checks.
7. Build staging APKs and verify installation/update behaviour on a physical Android device.
8. Report changed files, test evidence and artifact links. Do not merge, tag, publish, or touch production without separate explicit approval.
