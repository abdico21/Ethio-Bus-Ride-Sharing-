-- Supabase's advisor flags pg_net when the extension itself is registered in public.
-- Recreate it under the dedicated extensions schema while preserving the reminder job.
SELECT cron.unschedule(jobid)
FROM cron.job
WHERE jobname = 'ethio-bus-trip-reminders';

DROP EXTENSION pg_net;
CREATE EXTENSION pg_net WITH SCHEMA extensions;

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
