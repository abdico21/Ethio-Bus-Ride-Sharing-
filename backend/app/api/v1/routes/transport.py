from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, Query
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_accessible_user
from app.core.db import get_session

router = APIRouter()


@router.get("/cities")
async def list_cities(
    _: dict = Depends(require_accessible_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """List Ethiopian cities represented by active transport stations."""
    result = await session.execute(
        text("""
            select distinct c.id, c.name, c.region
            from public.cities c
            join public.stations s on s.city_id = c.id
            join public.routes r on r.origin_station_id = s.id or r.destination_station_id = s.id
            where r.active = true
            order by c.name
        """)
    )
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.get("/routes")
async def list_routes(
    _: dict = Depends(require_accessible_user),
    session: AsyncSession = Depends(get_session),
    origin_station_id: UUID | None = None,
    destination_station_id: UUID | None = None,
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
) -> dict[str, Any]:
    """List active intercity routes and their station/city labels."""
    result = await session.execute(
        text(
            """
            select
                r.id,
                r.distance_km,
                r.operator_id,
                origin.id as origin_station_id,
                origin.name as origin_station,
                origin_city.name as origin_city,
                destination.id as destination_station_id,
                destination.name as destination_station,
                destination_city.name as destination_city
            from public.routes r
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            where r.active = true
              and (cast(:origin_station_id as uuid) is null or r.origin_station_id = cast(:origin_station_id as uuid))
              and (cast(:destination_station_id as uuid) is null or r.destination_station_id = cast(:destination_station_id as uuid))
            order by origin_city.name, destination_city.name, origin.name
            limit :limit offset :offset
            """
        ),
        {
            "origin_station_id": origin_station_id,
            "destination_station_id": destination_station_id,
            "limit": limit,
            "offset": offset,
        },
    )
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.get("/trips")
async def list_upcoming_trips(
    _: dict = Depends(require_accessible_user),
    session: AsyncSession = Depends(get_session),
    origin_city_id: int | None = Query(default=None, ge=1),
    destination_city_id: int | None = Query(default=None, ge=1),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
) -> dict[str, Any]:
    """List upcoming scheduled/boarding trips; no booking side effects."""
    result = await session.execute(
        text(
            """
            select
                t.id,
                t.departure_at,
                t.arrival_estimate_at,
                t.fare_minor,
                t.currency,
                t.status::text as status,
                r.id as route_id,
                r.distance_km,
                origin_city.id as origin_city_id,
                origin_city.name as origin_city,
                origin.name as origin_station,
                destination_city.id as destination_city_id,
                destination_city.name as destination_city,
                destination.name as destination_station,
                v.vehicle_type,
                v.seat_capacity
            from public.bus_trips t
            join public.routes r on r.id = t.route_id and r.active = true
            join public.stations origin on origin.id = r.origin_station_id
            join public.cities origin_city on origin_city.id = origin.city_id
            join public.stations destination on destination.id = r.destination_station_id
            join public.cities destination_city on destination_city.id = destination.city_id
            join public.vehicles v on v.id = t.vehicle_id and v.status = 'verified'
            where t.status in ('scheduled', 'boarding')
              and t.departure_at >= now()
              and (cast(:origin_city_id as bigint) is null or origin_city.id = cast(:origin_city_id as bigint))
              and (cast(:destination_city_id as bigint) is null or destination_city.id = cast(:destination_city_id as bigint))
            order by t.departure_at asc
            limit :limit offset :offset
            """
        ),
        {
            "origin_city_id": origin_city_id,
            "destination_city_id": destination_city_id,
            "limit": limit,
            "offset": offset,
        },
    )
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}
