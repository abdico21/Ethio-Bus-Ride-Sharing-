from collections.abc import AsyncIterator
from functools import lru_cache

from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import (
    AsyncEngine,
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)

from app.core.config import settings


@lru_cache(maxsize=1)
def get_engine() -> AsyncEngine:
    """Create the API's private PostgreSQL connection pool.

    DATABASE_URL must be stored as a server-side secret (for example, in the
    backend host's environment settings), never in a Flutter application.
    Supabase and other providers commonly supply a plain postgresql:// URL.
    This API uses SQLAlchemy's async engine, so normalize those URLs to the
    asyncpg driver instead of allowing SQLAlchemy to select psycopg2.

    Supabase's transaction-mode PgBouncer pooler does not safely support
    asyncpg's default prepared-statement cache. Disable that cache to avoid
    DuplicatePreparedStatementError when pooled connections are reused.
    """
    database_url = make_url(settings.database_url)
    if database_url.drivername in {"postgres", "postgresql"}:
        database_url = database_url.set(drivername="postgresql+asyncpg")

    return create_async_engine(
        database_url,
        pool_pre_ping=True,
        pool_size=2,
        max_overflow=2,
        pool_timeout=10,
        connect_args={"statement_cache_size": 0},
    )


@lru_cache(maxsize=1)
def get_session_factory() -> async_sessionmaker[AsyncSession]:
    return async_sessionmaker(get_engine(), expire_on_commit=False)


async def get_session() -> AsyncIterator[AsyncSession]:
    async with get_session_factory()() as session:
        yield session
