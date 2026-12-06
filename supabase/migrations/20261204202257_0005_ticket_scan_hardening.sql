-- One successful boarding admission per ticket. Duplicate attempts remain auditable.
create unique index if not exists ticket_scans_one_accepted_per_ticket_uidx
    on public.ticket_scans (ticket_id)
    where result = 'accepted';

-- Support scan-history checks and foreign-key maintenance.
create index if not exists ticket_scans_ticket_scanned_at_idx
    on public.ticket_scans (ticket_id, scanned_at desc);
create index if not exists ticket_scans_scanned_by_scanned_at_idx
    on public.ticket_scans (scanned_by, scanned_at desc);
