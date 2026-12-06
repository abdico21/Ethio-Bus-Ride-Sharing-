from app.api.v1.router import api_router
from app.api.v1.routes.bookings import list_my_trip_reminders


def test_passenger_reminder_endpoint_is_registered():
    paths = {route.path for route in api_router.routes}
    assert "/bookings/me/reminders" in paths
    assert list_my_trip_reminders.__name__ == "list_my_trip_reminders"
