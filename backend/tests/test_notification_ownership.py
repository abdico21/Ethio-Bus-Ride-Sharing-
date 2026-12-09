import pytest
from uuid import UUID

from app.api.v1.routes import notifications


USER_ID = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
OTHER_USER_ID = "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
NOTIFICATION_ID = UUID("cccccccc-cccc-cccc-cccc-cccccccccccc")


class FakeMappings:
    def __init__(self, rows=None, row=None):
        self.rows = rows or []
        self.row = row

    def all(self):
        return self.rows

    def first(self):
        return self.row


class FakeResult:
    def __init__(self, rows=None, row=None):
        self.rows = rows or []
        self.row = row

    def mappings(self):
        return FakeMappings(self.rows, self.row)

    def first(self):
        return self.row


class FakeSession:
    def __init__(self, result):
        self.result = result
        self.statement = ""
        self.params = None
        self.commits = 0
        self.rollbacks = 0

    async def execute(self, statement, params):
        self.statement = str(statement)
        self.params = params
        return self.result

    async def commit(self):
        self.commits += 1

    async def rollback(self):
        self.rollbacks += 1


@pytest.mark.asyncio
async def test_notification_list_is_scoped_to_authenticated_user():
    session = FakeSession(FakeResult(rows=[]))

    result = await notifications.list_notifications(
        user={"user_id": USER_ID},
        session=session,
        unread_only=True,
        limit=20,
        offset=0,
    )

    assert result == {"items": [], "limit": 20, "offset": 0}
    assert "where user_id = :user_id" in session.statement
    assert session.params["user_id"] == USER_ID
    assert session.params["unread_only"] is True


@pytest.mark.asyncio
async def test_mark_notification_read_cannot_update_another_users_notification():
    session = FakeSession(FakeResult(row=None))

    from fastapi import HTTPException

    with pytest.raises(HTTPException) as error:
        await notifications.mark_notification_read(
            notification_id=NOTIFICATION_ID,
            user={"user_id": USER_ID},
            session=session,
        )

    assert error.value.status_code == 404
    assert "where id = :id and user_id = :user_id" in session.statement
    assert session.params == {"id": str(NOTIFICATION_ID), "user_id": USER_ID}
    assert session.rollbacks == 1
    assert session.commits == 0


@pytest.mark.asyncio
async def test_device_unregister_only_targets_the_authenticated_users_token():
    session = FakeSession(FakeResult(row=None))

    result = await notifications.unregister_device(
        token="fcm-token-" + "x" * 40,
        user={"user_id": USER_ID},
        session=session,
    )

    assert result == {"deleted": False}
    assert "where user_id = :user_id and fcm_token = :token" in session.statement
    assert session.params["user_id"] == USER_ID
    assert session.commits == 1


@pytest.mark.asyncio
async def test_device_registration_cannot_reassign_another_users_token():
    from fastapi import HTTPException
    from app.api.v1.routes.notifications import DeviceRegistration, register_device

    token = "fcm-token-" + "y" * 40
    session = FakeSession(FakeResult(row=None))

    with pytest.raises(HTTPException) as error:
        await register_device(
            payload=DeviceRegistration(token=token, platform="android"),
            user={"user_id": USER_ID},
            session=session,
        )

    assert error.value.status_code == 409
    assert "where public.notification_devices.user_id = excluded.user_id" in session.statement
    assert session.params["user_id"] == USER_ID
    assert session.params["token"] == token
    assert session.rollbacks == 1
    assert session.commits == 0
