# Passenger staging build

This directory is built by the Android Passenger staging v3 workflow.

- Application ID: `et.ethiobus.staging.ethio_bus_passenger_v3`
- Supabase email callback: `et.ethiobus.staging.passenger.v3://auth-callback`
- Backend: `https://ethio-bus-api-staging-90so.onrender.com/api/v1`

The Passenger v3 callback must also be present in the staging Supabase Auth redirect URL allowlist before email-confirmation testing. This note documents staging configuration only; it does not change production settings.
