from fastapi import APIRouter, Depends

from app.core.auth import require_current_user

router = APIRouter()


@router.get("/me")
async def get_my_profile(user: dict = Depends(require_current_user)):
    """Return the signed-in user's database-backed profile and assigned roles."""
    return user
