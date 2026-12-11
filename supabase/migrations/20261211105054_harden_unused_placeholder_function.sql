-- Harden an unused placeholder function if it exists in this environment.
-- Some Supabase projects may contain this generated placeholder outside the
-- tracked schema. Keep clean database rebuilds safe by making the change conditional.
do $$
begin
  if to_regprocedure('public.function_name()') is not null then
    execute 'REVOKE EXECUTE ON FUNCTION public.function_name() FROM PUBLIC, anon, authenticated';
    execute 'ALTER FUNCTION public.function_name() SET search_path = pg_catalog';
  end if;
end
$$;
