-- Durable scheduled trip reminders and safety incident reporting.
create table public.trip_reminders (
    id uuid primary key default gen_random_uuid(),
    booking_id uuid not null references public.bookings(id) on delete cascade,
    passenger_user_id uuid not null references public.profiles(id) on delete cascade,
    trip_id uuid not null references public.bus_trips(id) on delete cascade,
    reminder_kind text not null check (reminder_kind in ('24_hours', '2_hours')),
    scheduled_for timestamptz not null,
    sent_at timestamptz,
    created_at timestamptz not null default now(),
    unique (booking_id, reminder_kind)
);
create index trip_reminders_due_idx on public.trip_reminders(scheduled_for) where sent_at is null;

create or replace function public.schedule_booking_trip_reminders()
returns trigger language plpgsql security definer set search_path = public as $$
declare departure timestamptz;
begin
  if new.status = 'confirmed' and old.status is distinct from new.status and new.trip_id is not null then
    select departure_at into departure from public.bus_trips where id = new.trip_id;
    if departure is not null then
      if departure - interval '24 hours' > now() then
        insert into public.trip_reminders (booking_id, passenger_user_id, trip_id, reminder_kind, scheduled_for)
        values (new.id, new.passenger_user_id, new.trip_id, '24_hours', departure - interval '24 hours')
        on conflict (booking_id, reminder_kind) do nothing;
      end if;
      if departure - interval '2 hours' > now() then
        insert into public.trip_reminders (booking_id, passenger_user_id, trip_id, reminder_kind, scheduled_for)
        values (new.id, new.passenger_user_id, new.trip_id, '2_hours', departure - interval '2 hours')
        on conflict (booking_id, reminder_kind) do nothing;
      end if;
    end if;
  end if;
  return new;
end $$;
create trigger bookings_schedule_trip_reminders
  after update of status on public.bookings
  for each row execute function public.schedule_booking_trip_reminders();

create table public.trip_incidents (
    id uuid primary key default gen_random_uuid(),
    trip_id uuid not null references public.bus_trips(id),
    reporter_user_id uuid not null references public.profiles(id),
    category text not null check (category in ('medical', 'accident', 'safety', 'vehicle_breakdown', 'road_hazard', 'other')),
    severity text not null check (severity in ('low', 'medium', 'high', 'critical')),
    description text not null check (char_length(btrim(description)) between 5 and 2000),
    latitude double precision,
    longitude double precision,
    status text not null default 'open' check (status in ('open', 'acknowledged', 'resolved')),
    resolution_note text,
    acknowledged_by uuid references public.profiles(id),
    resolved_by uuid references public.profiles(id),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (latitude is null or latitude between -90 and 90),
    check (longitude is null or longitude between -180 and 180),
    check ((latitude is null) = (longitude is null))
);
create index trip_incidents_trip_created_idx on public.trip_incidents(trip_id, created_at desc);
create index trip_incidents_open_idx on public.trip_incidents(created_at desc) where status <> 'resolved';

alter table public.trip_reminders enable row level security;
alter table public.trip_incidents enable row level security;
revoke all on public.trip_reminders, public.trip_incidents from anon, authenticated;
