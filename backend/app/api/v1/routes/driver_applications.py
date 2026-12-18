from datetime import date
from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_accessible_user, require_roles, require_user
from app.core.db import get_session

router = APIRouter()


async def require_verified_driver_applicant(
    user: dict = Depends(require_accessible_user),
    claims: dict = Depends(require_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    """Require a confirmed email OR phone belonging to the authenticated Supabase user."""
    result = await session.execute(text("""
        select email, email_confirmed_at, phone, phone_confirmed_at, raw_user_meta_data
        from auth.users
        where id = :user_id
    """), {"user_id": user["user_id"]})
    auth_user = result.mappings().one_or_none()
    if auth_user is None:
        raise HTTPException(403, "Verify your email address or phone number before submitting or viewing a driver application.")

    email = auth_user.get("email")
    phone = auth_user.get("phone")
    metadata = auth_user.get("raw_user_meta_data") or {}
    phone_password_account = bool(metadata.get("phone_login") and metadata.get("phone_e164"))
    email_verified = bool(auth_user.get("email_confirmed_at") and email) and not phone_password_account
    phone_verified = bool(auth_user.get("phone_confirmed_at") and phone)
    # Phone/password accounts intentionally have no proof of phone ownership.
    if not (email_verified or phone_verified or phone_password_account):
        raise HTTPException(403, "Verify your email address or phone number before submitting or viewing a driver application.")

    token_email = claims.get("email")
    token_phone = claims.get("phone")
    if email_verified and token_email and token_email.casefold() != email.casefold():
        raise HTTPException(403, "The authenticated email does not match the confirmed account email.")
    if phone_verified and token_phone and token_phone != phone:
        raise HTTPException(403, "The authenticated phone does not match the confirmed account phone.")

    return {
        **user,
        "verified_email": email if email_verified else None,
        "verified_phone": phone if phone_verified else None,
        "unverified_phone": metadata.get("phone_e164") if phone_password_account else None,
    }


class DriverApplicationCreate(BaseModel):
    license_number: str = Field(min_length=3, max_length=80)
    license_class: str = Field(min_length=1, max_length=30)
    license_expiry_date: date
    experience_years: int = Field(ge=0, le=60)
    contact_phone: str = Field(min_length=7, max_length=30)
    notes: str | None = Field(default=None, max_length=1000)


class DriverApplicationReview(BaseModel):
    status: str = Field(pattern="^(approved|rejected)$")
    review_note: str | None = Field(default=None, max_length=500)


@router.post("", status_code=201)
async def submit_driver_application(
    application: DriverApplicationCreate,
    user: dict = Depends(require_verified_driver_applicant),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    if application.license_expiry_date <= date.today():
        raise HTTPException(422, "Driver license must not be expired.")
    existing = await session.execute(text("""
        select id, status from public.driver_applications
        where applicant_user_id = :user_id
    """), {"user_id": user["user_id"]})
    if existing.mappings().one_or_none():
        raise HTTPException(409, "You already have a driver application. Check its status or contact support.")
    try:
        result = await session.execute(text("""
            insert into public.driver_applications
              (applicant_user_id, license_number, license_class, license_expiry_date,
               experience_years, contact_phone, notes)
            values (:user_id, :license_number, :license_class, :license_expiry_date,
                    :experience_years, :contact_phone, :notes)
            returning id, license_number, license_class, license_expiry_date,
                      experience_years, contact_phone, notes, status, created_at
        """), {"user_id": user["user_id"], **application.model_dump()})
        row = dict(result.mappings().one())
        await session.commit()
        return row
    except IntegrityError as exc:
        await session.rollback()
        original = getattr(exc, "orig", None)
        sqlstate = getattr(original, "sqlstate", None) or getattr(original, "pgcode", None)
        if sqlstate == "23505":
            raise HTTPException(409, "A driver application or this licence number is already registered.") from exc
        raise


@router.get("/mine")
async def my_driver_application(
    user: dict = Depends(require_verified_driver_applicant),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select id, license_number, license_class, license_expiry_date,
               experience_years, contact_phone, notes, status, review_note,
               created_at, reviewed_at
        from public.driver_applications where applicant_user_id = :user_id
    """), {"user_id": user["user_id"]})
    row = result.mappings().one_or_none()
    return {"application": dict(row) if row else None}


@router.get("/admin")
async def list_driver_applications(
    status: str | None = Query(default=None, pattern="^(pending|approved|rejected)$"),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select a.id, a.applicant_user_id, p.full_name as applicant_name,
               p.phone_e164 as profile_phone, a.license_number, a.license_class,
               a.license_expiry_date, a.experience_years, a.contact_phone,
               a.notes, a.status, a.review_note, a.created_at
        from public.driver_applications a
        join public.profiles p on p.id = a.applicant_user_id
        where (cast(:status as text) is null or a.status::text = cast(:status as text))
        order by a.created_at desc limit 100
    """), {"status": status})
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.patch("/admin/{application_id}")
async def review_driver_application(
    application_id: UUID,
    review: DriverApplicationReview,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select * from public.driver_applications
        where id = :id for update
    """), {"id": str(application_id)})
    application = result.mappings().one_or_none()
    if application is None:
        raise HTTPException(404, "Driver application not found")
    if application["status"] != "pending":
        raise HTTPException(409, "This driver application has already been reviewed")
    if review.status == "approved" and application["license_expiry_date"] <= date.today():
        raise HTTPException(409, "The driver's license has expired; approval is blocked.")
    if review.status == "approved":
        await session.execute(text("""
            insert into public.user_roles (user_id, role)
            values (:user_id, 'driver') on conflict do nothing
        """), {"user_id": str(application["applicant_user_id"])})
    updated = await session.execute(text("""
        update public.driver_applications
        set status = :status, review_note = :note, reviewed_by = :admin_id,
            reviewed_at = now(), updated_at = now()
        where id = :id
        returning id, status, review_note, reviewed_at
    """), {"status": review.status, "note": review.review_note,
           "admin_id": admin["user_id"], "id": str(application_id)})
    row = dict(updated.mappings().one())
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, 'driver_application.reviewed', 'driver_application', :resource_id,
                cast(:metadata as jsonb))
    """), {"actor": admin["user_id"], "resource_id": str(application_id),
           "metadata": __import__("json").dumps({"status": review.status})})
    await session.commit()
    return row
