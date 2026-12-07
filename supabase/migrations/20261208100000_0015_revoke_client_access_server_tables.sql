-- Restrict server-managed transport records to trusted backend access.
-- All four Flutter apps use FastAPI for these resources; they do not query
-- these tables directly through the Supabase client. Keep service_role access.
REVOKE ALL PRIVILEGES ON TABLE
  public.audit_logs,
  public.booking_messages,
  public.notification_devices,
  public.operator_applications,
  public.payment_webhook_events,
  public.ticket_scans,
  public.trip_incidents,
  public.trip_location_updates,
  public.trip_reminders,
  public.wallet_journals
FROM anon, authenticated;
