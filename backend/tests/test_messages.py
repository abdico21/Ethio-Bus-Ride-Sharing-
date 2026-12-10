import pytest
from pydantic import ValidationError

from app.api.v1.routes.messages import MessageCreate


def test_message_body_is_trimmed_by_handler_and_length_bounded_by_schema():
    message = MessageCreate(body="Hello driver")
    assert message.body == "Hello driver"


def test_message_body_rejects_empty_and_oversized_values():
    with pytest.raises(ValidationError):
        MessageCreate(body="")
    with pytest.raises(ValidationError):
        MessageCreate(body="x" * 2001)

@pytest.mark.asyncio
async def test_message_history_null_cursor_is_explicitly_cast_for_asyncpg():
    from uuid import UUID

    from app.api.v1.routes.messages import list_booking_messages

    class Mappings:
        def __init__(self, first=None, rows=None):
            self.first_row = first
            self.rows = rows or []

        def first(self):
            return self.first_row

        def all(self):
            return self.rows

    class Result:
        def __init__(self, first=None, rows=None):
            self.data = Mappings(first, rows)

        def mappings(self):
            return self.data

    class Session:
        def __init__(self):
            self.calls = []
            self.results = [
                Result(first={
                    "booking_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa",
                    "passenger_user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb",
                    "driver_user_id": "cccccccc-cccc-cccc-cccc-cccccccccccc",
                    "booking_status": "confirmed",
                    "trip_status": "in_progress",
                }),
                Result(),
                Result(rows=[]),
            ]
            self.commits = 0
            self.rollbacks = 0

        async def execute(self, statement, params):
            self.calls.append((str(statement), params))
            return self.results.pop(0)

        async def commit(self):
            self.commits += 1

        async def rollback(self):
            self.rollbacks += 1

    session = Session()
    result = await list_booking_messages(
        booking_id=UUID("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"),
        user={"user_id": "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"},
        session=session,
        limit=50,
        before_id=None,
    )

    query, params = session.calls[2]
    assert "cast(:before_id as uuid) is null" in query
    assert params["before_id"] is None
    assert result == {"items": [], "limit": 50}
    assert session.commits == 1
    assert session.rollbacks == 0
