import logging
from collections.abc import Callable
from functools import lru_cache
from typing import Any

import jwt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jwt import PyJWKClient, PyJWTError
from jwt.exceptions import PyJWKClientConnectionError
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.core.db import get_session

logger = logging.getLogger(__name__)
bearer_scheme = HTTPBearer(auto_error=False)


@lru_cache(maxsize=1)
def get_jwks_client() -> PyJWKClient:
    if not settings.supabase_jwks_url:
        raise RuntimeError("SUPABASE_JWKS_URL is not configured")
    return PyJWKClient(settings.supabase_jwks_url, cache_jwk_set=True)


def require_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
) -> dict[str, Any]:
    """Validate a Supabase access token; JWT role claims are not app roles."""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Bearer access token required",
            headers={"WWW-Authenticate": "Bearer"},
        )

    missing = [
        name
        for name, value in (
            ("SUPABASE_ISSUER", settings.supabase_issuer),
            ("SUPABASE_JWKS_URL", settings.supabase_jwks_url),
        )
        if not value.strip()
    ]
    if missing:
        logger.error("Authentication configuration missing required variables: %s", ", ".join(missing))
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication is not configured",
        )

    try:
        signing_key = get_jwks_client().get_signing_key_from_jwt(credentials.credentials)
        claims = jwt.decode(
            credentials.credentials,
            signing_key.key,
            algorithms=["ES256", "RS256"],
            audience=settings.supabase_audience,
            issuer=settings.supabase_issuer,
            options={"require": ["exp", "sub", "iat"]},
        )
        if not claims.get("sub"):
            raise PyJWTError("Missing subject")
        return claims
    except PyJWKClientConnectionError as exc:
        logger.warning("Supabase JWKS endpoint is unavailable; token validation cannot complete")
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Authentication service is temporarily unavailable",
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired access token",
            headers={"WWW-Authenticate": "Bearer"},
        ) from exc


async def load_user_context(session: AsyncSession, user_id: str) -> dict[str, Any]:
    """Load authoritative profile state and roles from PostgreSQL."""
    try:
        identity = (
            await session.execute(
                text(
                    """
                    select current_database() as database_name,
                           current_schema() as schema_name,
                           current_user as database_user,
                           to_regclass('public.profiles')::text as profiles_relation,
                           to_regclass('public.user_roles')::text as user_roles_relation
                    """
                ),
                {},
            )
        ).mappings().one()
        logger.info(
            "Authorization DB target: database=%s schema=%s db_user=%s profiles=%s user_roles=%s",
            identity["database_name"],
            identity["schema_name"],
            identity["database_user"],
            identity["profiles_relation"] or "MISSING",
            identity["user_roles_relation"] or "MISSING",
        )

        profile_result = await session.execute(
            text(
                """
                select id, full_name, phone_e164, preferred_language, status::text as status,
                       phone_verified, phone_verified_at
                from public.profiles
                where id = :user_id
                """
            ),
            {"user_id": user_id},
        )
        profile = profile_result.mappings().one_or_none()
        if profile is None:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="User profile is not initialized",
            )

        role_result = await session.execute(
            text(
                """
                select role::text as role
                from public.user_roles
                where user_id = :user_id
                order by role::text
                """
            ),
            {"user_id": user_id},
        )
        roles = [row["role"] for row in role_result.mappings().all()]
        return {
            "user_id": str(profile["id"]),
            "full_name": profile["full_name"],
            "phone_e164": profile["phone_e164"],
            "phone_verified": bool(profile.get("phone_verified", False)),
            "phone_verified_at": profile.get("phone_verified_at"),
            "preferred_language": profile["preferred_language"],
            "account_status": profile["status"],
            "roles": roles,
        }
    except HTTPException:
        raise
    except SQLAlchemyError as exc:
        original = getattr(exc, "orig", None)
        sqlstate = getattr(original, "sqlstate", None) or getattr(original, "pgcode", None)
        safe_error = str(original or exc).replace("\n", " ")[:300]
        logger.error(
            "Authorization database lookup failed; exception_type=%s sqlstate=%s database_error=%s",
            type(exc).__name__,
            sqlstate or "unavailable",
            safe_error,
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="User authorization data is temporarily unavailable",
        ) from exc


async def require_current_user(
    claims: dict[str, Any] = Depends(require_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    return await load_user_context(session, claims["sub"])


async def require_accessible_user(
    user: dict[str, Any] = Depends(require_current_user),
) -> dict[str, Any]:
    if user["account_status"] in {"suspended", "rejected"}:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Account is {user['account_status']} and cannot access transport data",
        )
    return user


async def require_active_user(
    user: dict[str, Any] = Depends(require_current_user),
) -> dict[str, Any]:
    if user["account_status"] != "active":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Account is {user['account_status']}; active account approval is required",
        )
    return user


async def _is_operator_owner(session: AsyncSession, user_id: str) -> bool:
    result = await session.execute(
        text(
            """
            select exists (
                select 1
                from public.operators
                where owner_user_id = :user_id
            ) as is_operator_owner
            """
        ),
        {"user_id": user_id},
    )
    return bool(result.mappings().one()["is_operator_owner"])


async def require_operator_owner(
    user: dict[str, Any] = Depends(require_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Allow an active operator-role user or the authenticated owner of an operator organization."""
    if "operator" in user.get("roles", []):
        return user
    if await _is_operator_owner(session, user["user_id"]):
        return user
    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="This active account is not assigned to an operator organization.",
    )


async def require_driver_or_operator_owner(
    user: dict[str, Any] = Depends(require_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Allow drivers, operators, or an active owner of an operator organization."""
    if {"driver", "operator"}.intersection(user.get("roles", [])):
        return user
    if await _is_operator_owner(session, user["user_id"]):
        return user
    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="This account is not assigned as a driver or operator owner.",
    )


async def require_operator_owner_or_admin(
    user: dict[str, Any] = Depends(require_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Allow admins, operator-role users, or active owners of operator organizations."""
    if {"admin", "operator"}.intersection(user.get("roles", [])):
        return user
    if await _is_operator_owner(session, user["user_id"]):
        return user
    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="This account is not assigned to an operator organization.",
    )


def require_roles(*allowed_roles: str) -> Callable[..., Any]:
    allowed = frozenset(allowed_roles)
    if not allowed:
        raise ValueError("At least one role must be provided")

    async def role_dependency(
        user: dict[str, Any] = Depends(require_active_user),
    ) -> dict[str, Any]:
        if not allowed.intersection(user["roles"]):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Your account does not have permission for this operation",
            )
        return user

    return role_dependency
