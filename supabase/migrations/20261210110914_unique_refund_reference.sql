create unique index if not exists booking_cancellation_refund_reference_unique
    on public.booking_cancellation_requests (lower(btrim(refund_reference)))
    where refund_reference is not null;
