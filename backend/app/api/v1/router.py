from fastapi import APIRouter

from app.core.auth import require_operator_owner_or_admin, require_roles
from app.core.db import get_session
from app.payments.registry import PaymentProviderRegistry
from app.payments.router import create_payment_router

from app.api.v1.routes import admin, bookings, call_center, crew, driver_applications, incidents, jobs, messages, notifications, operator_applications, phone_verification, shared_rides, system, tickets, transport, users, wallet

api_router = APIRouter()
api_router.include_router(system.router, prefix="/system", tags=["system"])
api_router.include_router(users.router, prefix="/users", tags=["users"])
api_router.include_router(wallet.router, prefix="/wallet", tags=["wallet"])
api_router.include_router(transport.router, prefix="/transport", tags=["transport"])
api_router.include_router(crew.router, prefix="/crew", tags=["driver, operator and passenger tracking"])
api_router.include_router(admin.router, prefix="/admin", tags=["admin"])
api_router.include_router(phone_verification.router, prefix="/admin/phone-verification", tags=["admin phone verification"])
api_router.include_router(operator_applications.router, prefix="/operator-applications", tags=["operator applications"])
api_router.include_router(driver_applications.router, prefix="/driver-applications", tags=["driver applications"])

api_router.include_router(bookings.router, prefix="/bookings", tags=["bookings"])\napi_router.include_router(shared_rides.router, prefix="/shared-rides", tags=["shared rides"])
api_router.include_router(call_center.router, prefix="/call-center", tags=["call-center assistance"])
api_router.include_router(tickets.router, prefix="/tickets", tags=["tickets"])
api_router.include_router(notifications.router, prefix="/notifications", tags=["notifications"])
api_router.include_router(messages.router, prefix="/messages", tags=["passenger and driver messaging"])
api_router.include_router(incidents.router, prefix="/incidents", tags=["safety incidents"])
api_router.include_router(jobs.router, prefix="/internal/jobs", tags=["internal scheduled jobs"])


# No provider adapters or merchant accounts are registered by default.
# Checkout therefore fails closed with HTTP 503 until a reviewed provider adapter
# and its expected merchant account are configured server-side.
payment_router = create_payment_router(
    get_db_session=get_session,
    require_passenger=require_roles("passenger"),
    require_operator=require_operator_owner_or_admin,
    user_id_getter=lambda principal: principal["user_id"],
    providers=PaymentProviderRegistry(),
)
api_router.include_router(payment_router)
