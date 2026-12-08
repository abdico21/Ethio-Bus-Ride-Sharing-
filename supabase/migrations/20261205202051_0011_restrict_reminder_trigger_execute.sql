-- Restore the already-applied historical migration to the repository.
-- The trigger executes this function as part of a database event; client roles
-- do not need direct EXECUTE permission.
REVOKE EXECUTE ON FUNCTION public.schedule_booking_trip_reminders()
  FROM PUBLIC, anon, authenticated;
