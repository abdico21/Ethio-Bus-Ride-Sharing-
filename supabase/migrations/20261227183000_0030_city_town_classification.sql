-- Distinguish city and town reference records without guessing classifications.
-- Existing imported rows remain 'unspecified' until an administrator verifies them.
alter table public.cities
    add column location_type text not null default 'unspecified';

alter table public.cities
    add constraint cities_location_type_check
    check (location_type in ('city', 'town', 'unspecified'));

create index cities_location_type_region_idx
    on public.cities (country_code, location_type, region, name);
