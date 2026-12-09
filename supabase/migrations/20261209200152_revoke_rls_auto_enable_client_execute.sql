-- The RLS auto-enable event trigger is a privileged database hook.
-- Client API roles must not be able to invoke its SECURITY DEFINER function.
-- The PostgreSQL event trigger remains enabled and invokes the function normally.
revoke execute on function public.rls_auto_enable()
  from public, anon, authenticated, service_role;
