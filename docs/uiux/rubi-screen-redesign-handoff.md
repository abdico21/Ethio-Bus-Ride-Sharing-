# Rubi Bus Ride — Screen Redesign Handoff

Status: staging-only design handoff  
Branch: `design/rubi-international-ui-ux`  
Related PR: [#140 — modern international Rubi workspace design system](https://github.com/abdico21/Ethio-Bus-Ride-Sharing-/pull/140)

This document maps the approved MagicPath screen concepts to the existing Flutter workspaces. It is an implementation guide, not a claim that the preview data is connected to live APIs.

## Design references

- Operator operations and payments: https://designs.magicpath.ai/v1/sunny-valley-8902
- Admin platform oversight: https://designs.magicpath.ai/v1/lively-mountain-4839
- Unified five-workspace home/navigation: https://designs.magicpath.ai/v1/wisely-current-6643

Existing MagicPath project: `489008604557479936`.

## Non-negotiable implementation constraints

1. Keep all work on the staging design branch. Do not merge PR #140, publish a release/tag, or modify production.
2. Preserve all existing application IDs, signing configuration, deep links, authentication/session behavior, and installed app data.
3. Do not replace working feature flows with preview-only controls or static sample metrics.
4. Keep the Passenger, Driver, Operator, Admin, and Unified experiences in scope. The Unified app is not optional.
5. Preserve six locales: English, Amharic, Afaan Oromoo, Tigrinya, Somali, and Afar. Use the existing localization catalogs; do not hard-code English labels into production widgets.
6. Keep OpenStreetMap/flutter_map. Do not introduce a Google Maps dependency.
7. Preserve existing booking/capacity rules, GPS and shared-ride behavior, operator bank-transfer review, wallet/receipts/ticketing, and admin permissions.
8. Keep bank-account privacy: do not expose full sender account numbers; show only the existing masked reference/account details.
9. Treat all figures and names shown in the MagicPath previews as illustrative placeholders. Replace them with permission-checked staging API data, loading/empty/error states, and honest unavailable states.
10. No payment approval, rejection, user suspension, or other privileged action may be simulated as a successful backend action. Require the existing authorized API call and show its actual result.

## Workspace implementation map

### Passenger — ruby red

- Improve route discovery, departure comparison, booking steps, passenger trip/ticket status, receipts, and account/language settings.
- Keep the booking confirmation and capacity checks connected to the existing booking services.
- Keep QR tickets and receipts generated from the real booking record.
- Keep the role accent consistent with the approved Passenger brand assets.

### Driver — blue

- Improve today's trips, trip detail, GPS sharing status, passenger requests, and shared-ride controls.
- GPS permission and location-service states must be explicit and actionable.
- Do not request manual coordinate entry as a substitute for device GPS.
- Keep accept/reject and capacity updates connected to the existing trip/booking services.

### Operator — green

- Use the MagicPath Operator preview as a layout reference for departures, vehicle scheduling, booking overview, and transfer-review queue.
- Load all trips and payment submissions from authorized staging endpoints; do not ship sample names, amounts, or counts.
- Preserve the existing manual bank-transfer verification process. Approval/rejection must be API-backed, auditable, and permission-checked.
- Keep sender account details masked and show only allowed reference information.

### Admin — purple

- Use the MagicPath Admin preview as a layout reference for workspace health, users/roles, routes and regions, payments audit, localization, and system health.
- Replace preview status badges and alerts with actual admin-authorized data.
- Enforce server-side role checks for every privileged action; hiding a button is not authorization.
- Preserve the existing Ethiopian regional city/town catalogue and admin controls.

### Unified — Ruby brand

- Present all five workspace choices: Passenger, Driver, Operator, Admin, and Unified.
- Route each choice to the existing authenticated workspace entry; do not bypass authentication or role checks.
- Preserve the existing unified package identity, signing continuity, deep links, and local app data.
- Provide language selection and theme preference using the existing persistence mechanisms.

## Shared UI quality requirements

- Material 3; responsive layouts for compact Android phones and larger screens.
- Consistent role-specific colors: Passenger ruby red, Driver blue, Operator green, Admin purple, with the approved unified brand artwork unchanged.
- Clear typography and readable Ethiopic script rendering. Do not remove the existing Ethiopic font fallback/assets.
- Minimum 48dp interactive targets, visible focus/pressed/disabled states, and accessible labels.
- Light and dark themes with legible contrast. Validate actual text/background pairs rather than relying only on palette names.
- Avoid dense tables on phone-sized screens; use cards or horizontally scrollable data tables where appropriate.
- Every data-driven screen needs loading, empty, error, and stale/offline states.
- Avoid inventing data. Empty or unavailable backend data should be presented honestly.

## Validation checklist before a staging APK is offered

- [ ] Flutter analyze passes for all five apps/workspaces.
- [ ] Existing unit/widget tests pass; add focused tests for new screen states and navigation.
- [ ] All six locales render correctly, including Ethiopic scripts, and locale selection persists after restart.
- [ ] Passenger booking, capacity enforcement, tickets, and receipts still work.
- [ ] Driver GPS, shared-ride search/request, accept/reject, and trip status still work.
- [ ] Operator trip scheduling and bank-transfer review still work against staging APIs.
- [ ] Admin role/permission checks and regional city/town data still work.
- [ ] Unified navigation reaches all four workspaces without changing app identity or bypassing authentication.
- [ ] Signed staging APKs build for all five apps.
- [ ] Android emulator installation checks pass.
- [ ] User validates update/install behavior and core workflows on the physical Android device before any release decision.

## Current boundary

The MagicPath components are design references. Their interactions and sample content are not connected to the Flutter backend. This handoff does not change app source code, backend services, database state, production configuration, package IDs, or release state.
