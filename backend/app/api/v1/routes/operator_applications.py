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


async def require_verified_active_user(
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
        raise HTTPException(403, "Verify your representative email address or phone number before submitting or viewing an association application.")

    email = auth_user.get("email")
    phone = auth_user.get("phone")
    metadata = auth_user.get("raw_user_meta_data") or {}
    phone_password_account = bool(metadata.get("phone_login") and metadata.get("phone_e164"))
    email_verified = bool(auth_user.get("email_confirmed_at") and email) and not phone_password_account
    phone_verified = bool(auth_user.get("phone_confirmed_at") and phone)
    # Phone/password accounts intentionally have no proof of phone ownership.
    if not (email_verified or phone_verified or phone_password_account):
        raise HTTPException(403, "Verify your representative email address or phone number before submitting or viewing an association application.")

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


class OperatorApplicationCreate(BaseModel):
    legal_name: str = Field(min_length=2, max_length=200)
    display_name: str = Field(min_length=2, max_length=120)
    registration_number: str | None = Field(default=None, max_length=100)
    contact_phone: str = Field(min_length=7, max_length=30)
    contact_email: str = Field(min_length=5, max_length=254)
    notes: str | None = Field(default=None, max_length=1000)


class ApplicationReview(BaseModel):
    status: str = Field(pattern="^(approved|rejected)$")
    review_note: str | None = Field(default=None, max_length=500)


@router.post("", status_code=201)
async def submit_application(
    application: OperatorApplicationCreate,
    user: dict = Depends(require_verified_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    existing = await session.execute(text("""
        select id, status from public.operator_applications
        where applicant_user_id = :user_id
    """), {"user_id": user["user_id"]})
    prior = existing.mappings().one_or_none()
    if prior:
        raise HTTPException(409, "You already have an operator application. Check its status or contact support.")
    try:
        result = await session.execute(text("""
            insert into public.operator_applications
              (applicant_user_id, legal_name, display_name, registration_number,
               contact_phone, contact_email, notes)
            values (:user_id, :legal_name, :display_name, :registration_number,
                    :contact_phone, :contact_email, :notes)
            returning id, legal_name, display_name, registration_number,
                      contact_phone, contact_email, notes, status, created_at
        """), {"user_id": user["user_id"], **application.model_dump()})
        row = dict(result.mappings().one())
        await session.commit()
        return row
    except IntegrityError as exc:
        await session.rollback()
        original = getattr(exc, "orig", None)
        sqlstate = getattr(original, "sqlstate", None) or getattr(original, "pgcode", None)
        if sqlstate == "23505":
            raise HTTPException(409, "An operator application already exists for this account.") from exc
        raise


@router.get("/mine")
async def my_application(
    user: dict = Depends(require_verified_active_user),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select id, legal_name, display_name, registration_number, contact_phone,
               contact_email, notes, status, review_note, created_at, reviewed_at
        from public.operator_applications where applicant_user_id = :user_id
    """), {"user_id": user["user_id"]})
    row = result.mappings().one_or_none()
    return {"application": dict(row) if row else None}


@router.get("/admin")
async def list_applications(
    status: str | None = Query(default=None, pattern="^(pending|approved|rejected)$"),
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    query = """
        select a.id, a.applicant_user_id, p.full_name as applicant_name,
               p.phone_e164 as profile_phone, a.legal_name, a.display_name,
               a.registration_number, a.contact_phone, a.contact_email,
               a.notes, a.status, a.review_note, a.created_at
        from public.operator_applications a
        join public.profiles p on p.id = a.applicant_user_id
    """
    params: dict[str, Any] = {}
    if status is not None:
        # Avoid an untyped NULL parameter in asyncpg's prepared statement.
        query += "\nwhere a.status = :status"
        params["status"] = status
    query += "\norder by a.created_at desc limit 100"
    result = await session.execute(text(query), params)
    return {"items": [dict(row) for row in result.mappings().all()]}


@router.patch("/admin/{application_id}")
async def review_application(
    application_id: UUID,
    review: ApplicationReview,
    admin: dict = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select * from public.operator_applications
        where id = :id for update
    """), {"id": str(application_id)})
    app = result.mappings().one_or_none()
    if app is None:
        raise HTTPException(404, "Application not found")
    if app["status"] != "pending":
        raise HTTPException(409, "This application has already been reviewed")
    operator_id = None
    if review.status == "approved":
        created = await session.execute(text("""
            insert into public.operators
              (owner_user_id, legal_name, display_name, registration_number)
            values (:owner_id, :legal_name, :display_name, :registration_number)
            returning id
        """), {"owner_id": str(app["applicant_user_id"]), "legal_name": app["legal_name"],
               "display_name": app["display_name"], "registration_number": app["registration_number"]})
        operator_id = str(created.scalar_one())
        await session.execute(text("""
            insert into public.user_roles (user_id, role)
            values (:user_id, 'operator') on conflict do nothing
        """), {"user_id": str(app["applicant_user_id"])})
    updated = await session.execute(text("""
        update public.operator_applications
        set status = :status, review_note = :note, reviewed_by = :admin_id,
            reviewed_at = now(), updated_at = now()
        where id = :id
        returning id, status, review_note, reviewed_at
    """), {"status": review.status, "note": review.review_note,
           "admin_id": admin["user_id"], "id": str(application_id)})
    row = dict(updated.mappings().one())
    row["operator_id"] = operator_id
    await session.execute(text("""
        insert into public.audit_logs (actor_user_id, action, resource_type, resource_id, metadata)
        values (:actor, 'operator_application.reviewed', 'operator_application', :resource_id,
                cast(:metadata as jsonb))
    """), {"actor": admin["user_id"], "resource_id": str(application_id),
           "metadata": __import__("json").dumps({"status": review.status, "operator_id": operator_id})})
    await session.commit()
    return row
