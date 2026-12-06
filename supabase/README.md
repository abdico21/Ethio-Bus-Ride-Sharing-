# Supabase database

This directory contains the migration history for the dedicated Ethio Bus Ride-Sharing
Supabase project (`dsfgquxloatkaewcrobl`). Do not use these migrations against WiseSell AI
or any unrelated Supabase project.

## Applied migration history

| Version | Migration | Status |
|---|---|---|
| `20261204194602` | `0001_core_transport_schema` | Applied and verified |
| `20261204194623` | `0002_enforce_wallet_journal_balance` | Applied and verified |
| `20261204194659` | `0003_create_profile_on_signup` | Applied and verified |
| `20261204201806` | `0004_payment_idempotency_and_webhook_events` | Applied and verified |

The local filenames retain the exact versions reported by the live Supabase migration
history. Before adding further migrations, compare this directory with the live migration
list. Never replay a migration under a different version or apply it to another project.

No production payment provider credentials or database secrets belong in this directory.
