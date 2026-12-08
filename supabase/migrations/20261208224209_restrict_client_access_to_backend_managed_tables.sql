-- Restrict direct Data API access to backend-managed transport tables.
-- Flutter apps use Supabase Auth/Storage directly and FastAPI for business records.

REVOKE ALL PRIVILEGES ON TABLE
  public.audit_logs,
  public.bank_transfer_submissions,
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

-- New public-schema objects must not inherit broad client access.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON TABLES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE ALL ON SEQUENCES FROM anon, authenticated;
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
  REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC, anon, authenticated;

-- Trigger functions are internal and must not be exposed as client RPCs.
REVOKE EXECUTE ON FUNCTION public.schedule_booking_trip_reminders()
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.assert_wallet_journal_balanced()
  FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.reject_wallet_mutation()
  FROM PUBLIC, anon, authenticated;
