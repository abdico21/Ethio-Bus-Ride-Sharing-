-- These SECURITY DEFINER functions are trigger handlers, not public RPC APIs.
-- PostgreSQL executes trigger functions through their triggers; API roles do not
-- need direct EXECUTE permission to fire the associated triggers.
REVOKE EXECUTE ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.schedule_booking_trip_reminders() FROM PUBLIC, anon, authenticated, service_role;
