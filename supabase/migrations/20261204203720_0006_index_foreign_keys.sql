-- Add indexes for frequently joined/referenced foreign-key columns.
-- This migration was already applied to the dedicated Ethio Bus Supabase project.
CREATE INDEX IF NOT EXISTS idx_audit_logs_actor_user_id ON public.audit_logs (actor_user_id);
CREATE INDEX IF NOT EXISTS idx_bookings_seat_id ON public.bookings (seat_id);
CREATE INDEX IF NOT EXISTS idx_bookings_trip_id ON public.bookings (trip_id);
CREATE INDEX IF NOT EXISTS idx_bus_trips_driver_user_id ON public.bus_trips (driver_user_id);
CREATE INDEX IF NOT EXISTS idx_bus_trips_route_id ON public.bus_trips (route_id);
CREATE INDEX IF NOT EXISTS idx_bus_trips_vehicle_id ON public.bus_trips (vehicle_id);
CREATE INDEX IF NOT EXISTS idx_routes_destination_station_id ON public.routes (destination_station_id);
CREATE INDEX IF NOT EXISTS idx_routes_operator_id ON public.routes (operator_id);
CREATE INDEX IF NOT EXISTS idx_routes_origin_station_id ON public.routes (origin_station_id);
CREATE INDEX IF NOT EXISTS idx_shared_rides_driver_user_id ON public.shared_rides (driver_user_id);
CREATE INDEX IF NOT EXISTS idx_shared_rides_vehicle_id ON public.shared_rides (vehicle_id);
CREATE INDEX IF NOT EXISTS idx_vehicles_operator_id ON public.vehicles (operator_id);
CREATE INDEX IF NOT EXISTS idx_vehicles_owner_user_id ON public.vehicles (owner_user_id);
CREATE INDEX IF NOT EXISTS idx_wallet_entries_journal_id ON public.wallet_entries (journal_id);
