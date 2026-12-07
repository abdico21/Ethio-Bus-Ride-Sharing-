-- Restrict server-managed tables to the trusted backend/database roles.
-- Flutter clients authenticate with Supabase Auth but access application data
-- through the FastAPI API; no mobile app uses the Supabase Data API directly.
-- RLS remains enabled. The backend's database connection is not affected.

revoke all privileges on table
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
from anon, authenticated;

-- Explicitly retain backend/service-role access where applicable.
grant all privileges on table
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
to service_role;
