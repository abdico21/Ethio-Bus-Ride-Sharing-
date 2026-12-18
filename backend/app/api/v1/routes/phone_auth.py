"""Phone-number + password authentication without SMS or Supabase Phone provider.

The phone number is an account identifier, not a verified identity claim. Supabase
Auth still owns password hashing, sessions, refresh tokens, and JWT issuance.
"""
from __future__ import annotations

import hashlib
import re
from typing import Any

import httpx
from fastapi import APIRouter, HTTPException, Request, status
from pydantic import BaseModel, Field

from app.core.config import settings

router = APIRouter()
_PHONE = re.compile(r"^\+[1-9][0-9]{7,14}$")


class PhoneCredentials(BaseModel):
    phone: str = Field(pattern=r"^\+[1-9][0-9]{7,14}$", min_length=9, max_length=16)
    password: str = Field(min_length=8, max_length=128)


class PhoneSignup(PhoneCredentials):
    full_name: str | None = Field(default=None, min_length=2, max_length=120)


def _auth_email(phone: str) -> str:
    """Stable opaque email alias used internally by Supabase email/password Auth."""
    digest = hashlib.sha256(phone.encode("utf-8")).hexdigest()
    return f"phone-{digest}@auth.ethiobus.invalid"


def _settings_ready() -> None:
    if not settings.supabase_url.strip() or not settings.supabase_anon_key.strip():
        raise HTTPException(status_code=503, detail="Phone/password authentication is not configured.")
    if not settings.supabase_service_role_key.strip():
        raise HTTPException(status_code=503, detail="Phone/password account creation is not configured on the staging API.")


async def _request_json(
    client: httpx.AsyncClient, method: str, url: str, **kwargs: Any
) -> dict[str, Any]:
    try:
        response = await client.request(method, url, **kwargs)
    except httpx.HTTPError as exc:
        raise HTTPException(status_code=503, detail="Authentication service is temporarily unavailable.") from exc
    try:
        payload = response.json()
    except ValueError:
        payload = {}
    if not response.is_success:
        message = str(payload.get("msg") or payload.get("message") or payload.get("error_description") or "")
        if response.status_code == 429:
            raise HTTPException(status_code=429, detail="Too many attempts. Please wait and try again.")
        if response.status_code in (400, 401, 422):
            # Never reveal whether a phone number has an existing account.
            raise HTTPException(status_code=401, detail="Phone number or password is invalid, or the account already exists.")
        raise HTTPException(status_code=503, detail="Authentication service could not complete the request.")
    if not isinstance(payload, dict):
        raise HTTPException(status_code=503, detail="Authentication service returned an invalid response.")
    return payload


@router.post("/signup", status_code=status.HTTP_201_CREATED)
async def phone_signup(body: PhoneSignup, request: Request) -> dict[str, str]:
    """Create a confirmed internal email/password identity; no SMS is sent."""
    _settings_ready()
    phone = body.phone
    email = _auth_email(phone)
    base = settings.supabase_url.rstrip("/")
    timeout = httpx.Timeout(15.0, connect=5.0)
    async with httpx.AsyncClient(timeout=timeout) as client:
        await _request_json(
            client,
            "POST",
            f"{base}/auth/v1/admin/users",
            headers={
                "apikey": settings.supabase_service_role_key,
                "Authorization": f"Bearer {settings.supabase_service_role_key}",
                "Content-Type": "application/json",
            },
            json={
                "email": email,
                "password": body.password,
                "email_confirm": True,
                "user_metadata": {
                    "phone_e164": phone,
                    "full_name": (body.full_name or "").strip() or "Ethio Bus user",
                    "phone_login": True,
                    "phone_verified": False,
                },
            },
        )
        session = await _request_json(
            client,
            "POST",
            f"{base}/auth/v1/token?grant_type=password",
            headers={"apikey": settings.supabase_anon_key, "Content-Type": "application/json"},
            json={"email": email, "password": body.password},
        )
    refresh_token = session.get("refresh_token")
    if not isinstance(refresh_token, str) or not refresh_token:
        raise HTTPException(status_code=503, detail="Authentication service did not issue a session.")
    return {"refresh_token": refresh_token, "phone_verified": "false"}


@router.post("/login")
async def phone_login(body: PhoneCredentials, request: Request) -> dict[str, str]:
    """Exchange a phone identifier and password for a normal Supabase session."""
    _settings_ready()
    base = settings.supabase_url.rstrip("/")
    timeout = httpx.Timeout(15.0, connect=5.0)
    async with httpx.AsyncClient(timeout=timeout) as client:
        session = await _request_json(
            client,
            "POST",
            f"{base}/auth/v1/token?grant_type=password",
            headers={"apikey": settings.supabase_anon_key, "Content-Type": "application/json"},
            json={"email": _auth_email(body.phone), "password": body.password},
        )
    refresh_token = session.get("refresh_token")
    if not isinstance(refresh_token, str) or not refresh_token:
        raise HTTPException(status_code=503, detail="Authentication service did not issue a session.")
    return {"refresh_token": refresh_token, "phone_verified": "false"}
