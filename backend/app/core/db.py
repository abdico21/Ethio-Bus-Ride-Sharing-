from collections.abc import AsyncIterator
from functools import lru_cache
from uuid import uuid4

from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.pool import NullPool

from app.core.config import settings


@lru_cache(maxsize=1)
def get_engine() -> AsyncEngine:
    """Create the API's private PostgreSQL connection pool.

    DATABASE_URL is a server-side secret and must never be shipped in a
    Flutter application. Normalize provider PostgreSQL URLs for asyncpg.

    Supabase transaction-mode PgBouncer can reuse a server-side connection
    for different client connections. Use NullPool and a unique prepared
    statement name for every prepare operation so statements from different
    client connections cannot collide on a reused PgBouncer connection.
    """
    database_url = make_url(settings.database_url)
    if database_url.drivername in {"postgres", "postgresql"}:
        database_url = database_url.set(drivername="postgresql+asyncpg")

    return create_async_engine(
        database_url,
        poolclass=NullPool,
        pool_pre_ping=True,
        connect_args={
            "statement_cache_size": 0,
            "prepared_statement_name_func": lambda: f"__asyncpg_{uuid4()}__",
        },
    )


@lru_cache(maxsize=1)
def get_session_factory() -> async_sessionmaker[AsyncSession]:
    return async_sessionmaker(get_engine(), expire_on_commit=False)


async def get_session() -> AsyncIterator[AsyncSession]:
    async with get_session_factory()() as session:
        yield session
