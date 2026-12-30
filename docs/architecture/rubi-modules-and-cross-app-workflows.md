# Rubi Bus Ride — Module Map and Cross-App Workflow

Status: staging architecture and navigation handoff; implementation is phased and must preserve existing behavior.
Target branch: `design/rubi-international-ui-ux`
Applies to: unified Rubi app plus Passenger, Driver, Operator and Admin apps.

## 1. Product architecture

Rubi is one transport platform with four role workspaces, not four disconnected products. The unified app is the entry point and role switcher. The four standalone apps expose the same role capabilities in separate packages. All clients use the same staging API and authoritative records.

**Shared platform services**
- Identity and access: phone/password sign-in, profile, role assignment, session and permission checks.
- Transport catalogue: Ethiopian regions/cities/towns, stations, routes, vehicles, schedules and trip availability.
- Booking: seat inventory, booking holds, passenger manifests, cancellation and refund requests.
- Shared rides: driver ride offers, passenger search/request, accept/reject, capacity and operator/admin oversight.
- Trip execution: driver assignment, trip lifecycle, GPS/location sharing, map/tracking and incidents.
- Money: wallet ledger, bank-transfer submissions, manual verification/review, booking payment and reconciliation.
- Ticketing: signed ticket issuance, passenger ticket list, receipt, QR validation/scanning.
- Communication: notifications, booking chat/messages, call-centre assistance and incident follow-up.
- Governance: users/roles, operator/driver applications, fleet/reference data, audit activity, reports and reconciliation.
- Cross-cutting: six-language localization (English, Amharic, Afaan Oromoo, Tigrinya, Somali, Afar/Qafar), accessibility, offline/error states and OpenStreetMap.

The backend remains authoritative for roles, capacity, fare, booking/payment state, ticket issuance and review decisions. A hidden menu item is never an authorization control.

## 2. Module ownership by app

### Passenger workspace
1. **Home & journey search** — origin/destination, swap, date, passenger count, city autocomplete and search.
2. **Trips & booking** — result list, trip detail, seat selection, booking hold, cancellation and refund request.
3. **Shared rides** — discover offers, request seats, track request decision and view confirmed shared ride.
4. **My trips & tickets** — upcoming/past bookings, ticket detail, signed QR and PDF receipt.
5. **Wallet & payments** — balance/ledger, deposit instructions, bank-transfer proof/reference, review status and pay for booking.
6. **Live trip & safety** — trip tracking, messages, incident reporting and assistance.
7. **Inbox & account** — notifications, call-centre requests, profile, language and settings.

### Driver workspace
1. **Today dashboard** — assigned trip, next action, departure, route, vehicle, passenger count and exceptions.
2. **Trip operations** — assignment details, passenger manifest, trip start/progress/complete and trip history.
3. **Requests & shared rides** — received requests/offers, accept/reject, remaining capacity and request history.
4. **GPS & navigation** — permission explainer, location-sharing toggle, current/last update, stale/offline/disabled states and OpenStreetMap view.
5. **Ticket validation** — scanner, live server verification, duplicate-scan prevention and scan result.
6. **Safety & communication** — incident reporting, booking chat and notifications.
7. **Driver account** — application/status, profile, language and settings.

### Operator workspace
1. **Operations overview** — today's departures, service vehicles, unassigned trips and action-required queues.
2. **Schedule & trips** — create/update trips, route/time, assign vehicle/driver, capacity and trip status.
3. **Fleet & crew** — vehicles, drivers, availability, applications and assignment eligibility.
4. **Shared-ride oversight** — ride/request status, capacity conflicts and escalation.
5. **Payments & wallet review** — pending/approved/rejected bank transfers and wallet deposits; verify receiving bank independently before approval.
6. **Ticket & boarding operations** — ticket scan/validation where authorized, trip manifest and boarding exceptions.
7. **Incidents & support** — incidents, booking messages, notifications and call-centre escalations.
8. **Operator account** — company/profile, application status, language and settings.

### Admin workspace
1. **Platform overview** — live platform metrics, operational alerts and time-bounded activity.
2. **Users & access** — search users, status, role assignment and phone verification with explicit confirmation.
3. **Locations & reference data** — region/zone/city/town, stations, routes and catalogue health.
4. **Trips, fleet & operators** — operators, vehicles, routes, trips and controlled status changes.
5. **Shared-ride oversight** — cross-operator requests, capacity and exception monitoring.
6. **Money governance** — payment/refund reconciliation, wallet deposit oversight and audit trail; operator review ownership must remain explicit.
7. **Safety & service** — incidents, driver/operator applications and call-centre queue.
8. **Reports & audit** — actor, action, target, timestamp, filters and export/report surfaces where supported.
9. **Admin account** — profile, notifications, language and settings.

### Unified app shell
- Sign in once and load the authenticated account's assigned roles.
- Show only authorized workspaces, but re-check access on every protected route/API.
- Keep role switching, account summary, language and sign-out reachable.
- Enter each workspace without duplicating business records or bypassing that workspace's auth guard.
- Preserve existing package identity, signing, deep links, app data and role navigation.

## 3. Cross-app end-to-end workflows

### A. Scheduled intercity booking
1. Admin maintains location, station, route and reference catalogues.
2. Operator publishes a trip with route, departure, vehicle, driver, fare and capacity.
3. Passenger searches the shared trip catalogue and opens trip details.
4. Passenger selects seats and submits a booking request.
5. Backend validates availability and creates a pending booking/seat hold; duplicate submissions are idempotent.
6. Passenger pays using an approved wallet balance or submits a bank transfer.
7. Operator (or explicitly authorized Admin) independently verifies the receiving bank transaction and reviews the submission.
8. Backend confirms payment and booking atomically, then issues one signed ticket.
9. Passenger sees the confirmed booking, ticket and receipt; Driver sees the confirmed passenger manifest; Operator sees trip occupancy; Admin sees aggregate/audit status.
10. Driver validates ticket against live server state during boarding; scan is recorded once.

**Critical invariants:** client never sets fare/payment success; no ticket for pending/rejected/expired payment; one ticket per booking; no seat over-capacity; cancellation/refund state is visible to the relevant roles.

### B. Shared-ride workflow
1. Driver creates a shared-ride offer against an eligible vehicle/route/time and available seats.
2. Passenger searches offers and submits a seat request.
3. Driver receives the request and accepts or rejects it.
4. Backend rechecks remaining capacity under concurrency before acceptance.
5. Passenger receives the decision and sees the confirmed shared ride in My Trips.
6. Driver sees the accepted passenger and updated remaining capacity.
7. Operator oversees offers, requests and exceptions; Admin has cross-platform oversight.
8. Cancellation or trip completion updates all role views from the same server record.

**Critical invariants:** accepted seats cannot exceed vehicle capacity; a request is not a confirmed ride until the server accepts it; no client-only status changes.

### C. Trip execution and GPS
1. Operator assigns an eligible driver and vehicle to a scheduled trip.
2. Driver sees the assignment in Today and reviews the trip/manifest.
3. Driver grants location permission and explicitly starts sharing.
4. Driver app sends location updates to the existing tracking service; Passenger sees the authorized trip's live/last-known location.
5. Operator monitors trip progress and stale/offline signals; Admin sees permitted oversight.
6. Driver completes the trip; Passenger booking/ticket and operational trip history reflect the server-confirmed state.

### D. Wallet deposit and booking payment
1. Passenger views receiving bank instructions and submits amount, reference and only the permitted sender-account detail (last four digits).
2. Deposit remains pending and is not added to spendable balance.
3. Operator reviews the submission against the receiving bank statement; rejection includes a reason.
4. Backend posts an immutable balanced ledger entry only after approval.
5. Passenger sees updated available balance and can pay for a valid booking.
6. Successful wallet debit and booking confirmation are atomic; receipt/ticket are generated only after confirmation.
7. Admin monitors reconciliation and audit exceptions without silently bypassing operator review policy.

### E. Incidents, messages and support
1. Passenger or Driver raises an incident or assistance request from the relevant booking/trip.
2. Backend links the request to the trip/booking and notifies authorized support roles.
3. Operator handles operational incidents; Admin handles escalated/platform-wide cases; call-centre agents use the assistance queue.
4. Updates and resolution are visible to the reporter and authorized staff; sensitive details remain role-scoped.

### F. Applications and onboarding
1. Driver/Operator submits an application and required details.
2. Authorized Operator/Admin reviews the application and records a decision.
3. Approved role assignment becomes available through the shared identity service.
4. Unified workspace chooser refreshes assigned workspaces; standalone app sign-in still enforces server-side role access.

## 4. Navigation order and cross-workspace hand-offs

Keep primary navigation to five destinations maximum. Secondary tools belong under a clearly labelled More/Account section.

| App | Primary navigation | Secondary modules |
|---|---|---|
| Passenger | Home · Search · My trips · Wallet · Account | Shared rides, tracking, tickets, incidents, chat, assistance, notifications |
| Driver | Today · Requests · GPS · Trips · Account | Shared rides, scanner, incidents, chat, notifications, application |
| Operator | Overview · Schedule · Fleet · Payments · Account | Shared-ride oversight, scanners, incidents, support, notifications |
| Admin | Overview · Users · Locations · Operations · Reports | Fleet, applications, shared rides, reconciliation, refunds, incidents, call centre, audit |

Cross-app hand-offs must use the same stable booking/trip/ride/request/payment/ticket IDs. A status update should appear in each role's next relevant screen after server confirmation; do not copy records between apps or invent local-only statuses.

## 5. Shared state model and ownership

| Domain | Primary owner/action | Other workspaces receive |
|---|---|---|
| City/route/station catalogue | Admin | Passenger search, Driver/Operator route views |
| Scheduled trip & assignment | Operator | Passenger search, Driver Today, Admin oversight |
| Booking & seat hold | Passenger request; backend validation | Driver manifest, Operator occupancy, Admin audit |
| Shared ride offer/request | Driver offer; Passenger request; Driver decision | Operator/Admin oversight |
| GPS trip location | Driver publishes; backend stores | Passenger tracking, Operator monitoring, Admin authorized view |
| Bank transfer/deposit review | Operator review; backend ledger posting | Passenger status/balance, Admin reconciliation |
| Booking payment | Passenger initiates; backend validates | Operator trip occupancy, Passenger receipt/ticket, Admin reconciliation |
| Ticket issuance | Backend only after verified payment | Passenger ticket, Driver/Operator scan |
| Incident/support | Passenger/Driver report; Operator/Admin resolve by scope | Reporter status and authorized support queues |
| Roles/applications | Admin/authorized reviewer | Unified chooser and each app's server-side route guard |

## 6. Recommended code/module boundaries

Current Flutter workspaces contain substantial screen and API logic in each app's `lib/main.dart`. Rearrange incrementally into feature folders without changing API contracts or app entry points:

```
apps/
  rubi_bus_app/lib/
    app/                 # app shell, workspace chooser, role-aware navigation
    core/                # theme, localization, auth/session, API, errors
  passenger_app/lib/
    app/ core/
    features/
      home_search/ trips/ bookings/ shared_rides/ tickets/
      wallet_payments/ tracking/ incidents/ support/ notifications/ profile/
  driver_app/lib/
    app/ core/
    features/
      today/ trip_operations/ requests/ shared_rides/ gps/
      ticket_scanner/ incidents/ messages/ notifications/ profile/
  operator_app/lib/
    app/ core/
    features/
      overview/ schedules/ fleet_crew/ shared_ride_oversight/
      payment_review/ wallet_review/ ticket_operations/
      incidents/ support/ notifications/ profile/
  admin_app/lib/
    app/ core/
    features/
      overview/ users_access/ locations/ reference_data/
      trips_fleet/ shared_ride_oversight/ reconciliation/
      applications/ incidents/ call_center/ reports_audit/ profile/
backend/app/
  api/v1/routes/         # keep existing route contracts and authorization
  services/              # domain workflows and state transitions
  repositories/          # database access
  models/                 # shared domain entities and schemas
```

The tree is a target organization, not a command to duplicate shared business logic across packages. Extract only after tests capture the current behavior. Shared code can move to a common package only when all five app builds can consume it without changing package IDs or release signing.

## 7. Implementation sequence and acceptance gates

1. **Inventory and baseline:** map each current screen, API call, route guard and backend state transition to the module table. Record existing behavior before moving code.
2. **Navigation shell:** align labels, order, active states, More/Account placement and back-stack behavior in unified and standalone apps.
3. **Passenger flow:** search → trip details → seats → pending booking → payment → confirmed ticket/receipt.
4. **Driver flow:** Today → assigned trip → requests/shared ride → GPS → manifest/scanner → completion.
5. **Operator flow:** overview → schedule/assign → fleet/crew → payment review → shared-ride/incident oversight.
6. **Admin flow:** overview → users/roles → location catalogue → operations → reconciliation → reports/audit.
7. **Cross-app integration tests:** prove every hand-off uses the same backend record and state; test capacity races, duplicate requests/payments, permission denial, offline recovery and rejected submissions.
8. **Regression:** six languages and Ethiopic rendering, dark mode, accessibility, OpenStreetMap, auth/roles, bank transfer, wallet, receipts, tickets, GPS, shared rides and notifications.
9. **Release candidate:** CI, package/signature continuity, emulator install and physical-device update validation before distributing staging APKs.

### Acceptance checklist
- [ ] Unified app and all four standalone apps have matching module names, order and role boundaries.
- [ ] Every visible action has a working destination or explicit disabled/explanation state.
- [ ] Passenger booking/payment state matches Driver manifest and Operator trip occupancy.
- [ ] Shared-ride acceptance updates Passenger, Driver and Operator views and never exceeds capacity.
- [ ] Driver GPS permission/offline/stale states are understandable; Passenger tracking reflects server updates.
- [ ] Bank transfer stays pending until independent review; wallet balance changes only after backend ledger posting.
- [ ] Ticket appears only after confirmed booking/payment; scanner verifies live server state.
- [ ] Admin locations, roles, operations and reports use authorized backend data.
- [ ] All six languages, text scaling, dark mode and 48dp targets pass.
- [ ] No production configuration, secrets, package IDs, signing keys or installed user data are changed.

## 8. Guardrails

Staging only. Preserve the approved full-brand image unchanged, current package identities, signing continuity, deep links and installed app data. Do not change production Supabase, production services/secrets, enable a real-money provider, merge PR #140, tag or publish a release, or replace a physically validated APK without explicit approval. Keep the current API/database contracts stable while the module/navigation rearrangement is introduced in small tested steps.
