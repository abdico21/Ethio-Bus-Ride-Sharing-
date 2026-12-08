-- Index foreign keys used by bank-transfer review and booking lookups.
CREATE INDEX IF NOT EXISTS idx_bank_transfer_submissions_booking_id
  ON public.bank_transfer_submissions (booking_id);

CREATE INDEX IF NOT EXISTS idx_bank_transfer_submissions_reviewed_by
  ON public.bank_transfer_submissions (reviewed_by);
