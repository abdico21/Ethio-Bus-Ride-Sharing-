from typing import Any
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth import require_roles
from app.core.db import get_session

router = APIRouter()


class PhoneVerificationChange(BaseModel):
    verified: bool
    note: str = Field(min_length=8, max_length=500)

    @field_validator("note")
    @classmethod
    def normalize_note(cls, value: str) -> str:
        value = value.strip()
        if len(value) < 8:
            raise ValueError("Provide at least 8 characters explaining the verification decision.")
        return value


@router.get("")
async def list_phone_verification(
    verified: bool | None = Query(default=None),
    limit: int = Query(default=50, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    admin: dict[str, Any] = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    result = await session.execute(text("""
        select p.id::text as id, p.full_name, p.phone_e164,
               p.phone_verified, p.phone_verified_at,
               p.phone_verification_note, p.created_at
        from public.profiles p
        where p.phone_e164 is not null
          and (cast(:verified as boolean) is null or p.phone_verified = cast(:verified as boolean))
        order by p.phone_verified asc, p.created_at desc
        limit :limit offset :offset
    """), {"verified": verified, "limit": limit, "offset": offset})
    return {"items": [dict(row) for row in result.mappings().all()], "limit": limit, "offset": offset}


@router.patch("/{user_id}")
async def set_phone_verification(
    user_id: UUID,
    change: PhoneVerificationChange,
    admin: dict[str, Any] = Depends(require_roles("admin")),
    session: AsyncSession = Depends(get_session),
) -> dict[str, Any]:
    actor_id = str(admin["user_id"])
    if str(user_id) == actor_id:
        raise HTTPException(400, "Administrators cannot verify or revoke their own phone number.")

    result = await session.execute(text("""
        update public.profiles
        set phone_verified = :verified,
            phone_verified_at = case when :verified then now() else null end,
            phone_verified_by = case when :verified then cast(:actor_id as uuid) else null end,
            phone_verification_note = :note,
            updated_at = now()
        where id = :user_id and phone_e164 is not null
        returning id::text as id, full_name, phone_e164,
                  phone_verified, phone_verified_at, phone_verification_note
    """), {
        "verified": change.verified,
        "actor_id": actor_id,
        "note": change.note,
        "user_id": str(user_id),
    })
    row = result.mappings().one_or_none()
    if row is None:
        await session.rollback()
        raise HTTPException(404, "Account or phone number not found.")

    await session.execute(text("""
        insert into public.phone_verification_audit
          (subject_user_id, actor_user_id, action, note)
        values (:subject, :actor, :action, :note)
    """), {
        "subject": str(user_id),
        "actor": actor_id,
        "action": "verified" if change.verified else "revoked",
        "note": change.note,
    })
    await session.commit()
    return dict(row)
