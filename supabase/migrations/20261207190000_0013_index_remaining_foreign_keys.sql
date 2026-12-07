-- Cover the remaining foreign-key columns reported by Supabase Database Advisor.
-- These indexes support joins and parent-row updates/deletes; they do not change
-- row access or authorization behavior.
CREATE INDEX IF NOT EXISTS idx_operator_applications_reviewed_by
  ON public.operator_applications (reviewed_by);

CREATE INDEX IF NOT EXISTS idx_trip_incidents_acknowledged_by
  ON public.trip_incidents (acknowledged_by);

CREATE INDEX IF NOT EXISTS idx_trip_incidents_reporter_user_id
  ON public.trip_incidents (reporter_user_id);

CREATE INDEX IF NOT EXISTS idx_trip_incidents_resolved_by
  ON public.trip_incidents (resolved_by);

CREATE INDEX IF NOT EXISTS idx_trip_reminders_passenger_user_id
  ON public.trip_reminders (passenger_user_id);

CREATE INDEX IF NOT EXISTS idx_trip_reminders_trip_id
  ON public.trip_reminders (trip_id);
