-- Activate the durable trip reminder dispatcher using Supabase's free scheduler.
-- The shared job secret is stored in Supabase Vault and in the Render service
-- environment; it is intentionally not stored in this migration or repository.
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net;

SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'ethio-bus-trip-reminders';

SELECT cron.schedule(
  'ethio-bus-trip-reminders',
  '*/5 * * * *',
  $job$
    SELECT net.http_post(
      url := 'https://ethio-bus-api-staging-90so.onrender.com/api/v1/internal/jobs/trip-reminders/dispatch',
      headers := jsonb_build_object(
        'Content-Type', 'application/json',
        'X-Job-Secret', (
          SELECT decrypted_secret
          FROM vault.decrypted_secrets
          WHERE name = 'ethio_bus_staging_reminder_job_secret'
        )
      ),
      body := '{}'::jsonb,
      timeout_milliseconds := 120000
    );
  $job$
);
