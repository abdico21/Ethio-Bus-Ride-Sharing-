-- All transport business records are accessed through the authenticated FastAPI API.
-- Mobile clients use Supabase Auth and the narrowly scoped private Storage bucket only.
-- Remove legacy direct Data API grants from public business tables and RPC functions.
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public
  FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA public
  FROM PUBLIC, anon, authenticated;

-- Ownership-only was not sufficient for a user-editable account status column.
-- Profile changes are handled by the backend, not direct client UPDATE requests.
DROP POLICY IF EXISTS profile_update_own ON public.profiles;
