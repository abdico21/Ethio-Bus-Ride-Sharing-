from fastapi import APIRouter, Depends

from app.core.auth import require_current_user

router = APIRouter()


@router.get("/info")
async def system_info():
    return {
        "name": "Ethio Bus Ride-Sharing",
        "api_version": "v1",
        "modules": [
            "identity", "operators", "vehicles", "routes", "ride-sharing",
            "bus-services", "bookings", "payments", "wallet", "tickets",
            "tracking", "notifications", "reviews", "analytics", "admin"
        ],
        "status": "active-development",
        "available_read_apis": ["/api/v1/users/me", "/api/v1/transport/routes", "/api/v1/transport/trips"],
    }


@router.get("/me", include_in_schema=False)
async def current_user_compatibility_alias(user: dict = Depends(require_current_user)):
    """Backwards-compatible alias; roles/status now come from PostgreSQL."""
    return user
