-- Restore the already-applied historical migration to the repository.
-- These functions are invoked by trusted triggers, not directly by clients.
REVOKE EXECUTE ON FUNCTION public.assert_wallet_journal_balanced()
  FROM PUBLIC, anon, authenticated;

REVOKE EXECUTE ON FUNCTION public.reject_wallet_mutation()
  FROM PUBLIC, anon, authenticated;
