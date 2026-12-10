-- The RLS auto-enable event trigger is a privileged database hook.
-- Some Supabase environments provide this helper; clean local Supabase
-- rebuilds may not. Revoke client execution only when the function exists.
-- This keeps the migration portable without masking unrelated SQL errors.
DO $migration$
BEGIN
  IF to_regprocedure('public.rls_auto_enable()') IS NOT NULL THEN
    EXECUTE 'REVOKE EXECUTE ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated, service_role';
  END IF;
END
$migration$;
