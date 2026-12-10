# Supabase database

This directory contains the migration history for the dedicated Ethio Bus Ride-Sharing
Supabase project (`dsfgquxloatkaewcrobl`). Do not use these migrations against WiseSell AI
or any unrelated Supabase project.

## Migration history

The 27 migration versions below are recorded in the dedicated staging Supabase project.
The local migration filenames must match these versions exactly so a clean local rebuild
and future migration comparisons remain reproducible.

| Version | Migration |
|---|---|
| `20261204194602` | `0001_core_transport_schema` |
| `20261204194623` | `0002_enforce_wallet_journal_balance` |
| `20261204194659` | `0003_create_profile_on_signup` |
| `20261204201806` | `0004_payment_idempotency_and_webhook_events` |
| `20261204202257` | `0005_ticket_scan_hardening` |
| `20261204203720` | `0006_index_foreign_keys` |
| `20261205164715` | `0007_trip_location_tracking` |
| `20261205164723` | `0008_notifications_and_devices_compat` |
| `20261205164731` | `0009_booking_messages` |
| `20261205164746` | `0010_reminders_and_incidents` |
| `20261205202051` | `0011_restrict_reminder_trigger_execute` |
| `20261207142134` | `0012_operator_applications` |
| `20261207173631` | `0013_index_remaining_foreign_keys` |
| `20261207185127` | `0014_restrict_trigger_function_execute` |
| `20261208220344` | `0015_bank_transfer_review` |
| `20261208221236` | `0016_bank_transfer_proof_storage` |
| `20261208224209` | `restrict_client_access_to_backend_managed_tables` |
| `20261208224258` | `index_bank_transfer_submission_foreign_keys` |
| `20261208231008` | `bank_transfer_review_expiry` |
| `20261209172757` | `0018_driver_applications` |
| `20261209200152` | `revoke_rls_auto_enable_client_execute` |
| `20261209200304` | `revoke_public_schema_client_access` |
| `20261209200642` | `activate_trip_reminder_scheduler` |
| `20261209201336` | `reinstall_pg_net_in_extensions_schema` |
| `20261210110603` | `booking_cancellation_refund_review` |
| `20261210110914` | `unique_refund_reference` |
| `20261210144121` | `add_fk_supporting_indexes` |

## Rebuild locally

Install Docker and the Supabase CLI, then run from the repository root:

```sh
supabase start
supabase db reset --local --no-seed
```

This resets only the local Supabase database and replays every migration in order.
Do not add `--linked` or `--remote` to this validation workflow. CI intentionally
starts an isolated local Supabase stack without linking or authenticating to any hosted
project; it does not need project credentials or production secrets.

The CircleCI `supabase-migration-validation` job performs the same clean local rebuild
on the `staging` branch before the migration chain is treated as validated.

No production payment provider credentials or database secrets belong in this directory.
