-- Lock down the security-definer booking reminder trigger function.
-- It only references public-qualified application objects and pg_catalog built-ins.
-- An empty search_path prevents object-shadowing through writable schemas.
ALTER FUNCTION public.schedule_booking_trip_reminders() SET search_path = '';

REVOKE EXECUTE ON FUNCTION public.schedule_booking_trip_reminders()
  FROM PUBLIC, anon, authenticated;
