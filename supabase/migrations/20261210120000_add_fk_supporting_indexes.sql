-- Add covering indexes for foreign keys flagged by the staging performance advisor.
-- These indexes support joins and parent-row delete/update checks without changing RLS.
create index if not exists booking_cancellation_requests_payment_id_idx
    on public.booking_cancellation_requests (payment_id);

create index if not exists driver_applications_reviewed_by_idx
    on public.driver_applications (reviewed_by);
