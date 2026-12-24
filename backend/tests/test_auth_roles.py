"""Role and account-state authorization regression tests."""
import pytest
from fastapi import HTTPException

from app.core.auth import require_accessible_user, require_active_user, require_roles


@pytest.mark.parametrize(
    ("roles", "allowed", "expected_status"),
    [
        (["passenger"], ["passenger"], None),
        (["driver"], ["driver", "operator"], None),
        (["operator"], ["operator"], None),
        (["passenger"], ["driver"], 403),
        (["driver"], ["operator"], 403),
        ([], ["admin"], 403),
    ],
)
@pytest.mark.asyncio
async def test_role_dependency_allows_only_authorized_roles(roles, allowed, expected_status):
    dependency = require_roles(*allowed)
    user = {"roles": roles, "account_status": "active"}

    if expected_status is None:
        assert await dependency(user=user) == user
    else:
        with pytest.raises(HTTPException) as error:
            await dependency(user=user)
        assert error.value.status_code == expected_status
        assert error.value.detail == "Your account does not have permission for this operation"


@pytest.mark.parametrize("account_status", ["pending", "suspended", "rejected"])
@pytest.mark.asyncio
async def test_active_user_dependency_rejects_non_active_accounts(account_status):
    user = {"roles": ["passenger"], "account_status": account_status}

    with pytest.raises(HTTPException) as error:
        await require_active_user(user=user)

    assert error.value.status_code == 403
    assert "active account approval is required" in error.value.detail


@pytest.mark.asyncio
async def test_active_user_dependency_allows_active_account():
    user = {"roles": ["passenger"], "account_status": "active"}
    assert await require_active_user(user=user) == user


def test_role_dependency_requires_at_least_one_allowed_role():
    with pytest.raises(ValueError, match="At least one role must be provided"):
        require_roles()


@pytest.mark.asyncio
async def test_pending_account_can_submit_an_application():
    user = {"roles": ["passenger"], "account_status": "pending"}
    assert await require_accessible_user(user=user) == user


@pytest.mark.parametrize("account_status", ["suspended", "rejected"])
@pytest.mark.asyncio
async def test_inaccessible_account_cannot_submit_an_application(account_status):
    user = {"roles": ["passenger"], "account_status": account_status}
    with pytest.raises(HTTPException) as error:
        await require_accessible_user(user=user)
    assert error.value.status_code == 403



class OperatorOwnerResult:
    def __init__(self, is_owner):
        self.is_owner = is_owner

    def mappings(self):
        return self

    def one(self):
        return {"is_operator_owner": self.is_owner}


class OperatorOwnerSession:
    def __init__(self, is_owner):
        self.is_owner = is_owner
        self.calls = []

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return OperatorOwnerResult(self.is_owner)


@pytest.mark.asyncio
async def test_operator_role_passes_without_extra_ownership_query():
    from app.core.auth import require_operator_owner

    user = {"user_id": "operator-1", "roles": ["operator"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=False)
    assert await require_operator_owner(user=user, session=session) == user
    assert session.calls == []


@pytest.mark.asyncio
async def test_active_owner_can_access_operator_workspace_when_role_row_is_missing():
    from app.core.auth import require_operator_owner

    user = {"user_id": "operator-owner", "roles": ["passenger"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=True)
    assert await require_operator_owner(user=user, session=session) == user
    sql, params = session.calls[0]
    assert "from public.operators" in sql
    assert "owner_user_id = :user_id" in sql
    assert params == {"user_id": "operator-owner"}


@pytest.mark.asyncio
async def test_non_owner_without_operator_role_is_denied():
    from app.core.auth import require_operator_owner

    user = {"user_id": "passenger-1", "roles": ["passenger"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=False)
    with pytest.raises(HTTPException) as error:
        await require_operator_owner(user=user, session=session)
    assert error.value.status_code == 403
    assert "not assigned to an operator organization" in error.value.detail


@pytest.mark.asyncio
async def test_driver_or_operator_owner_dependency_allows_owner_without_role():
    from app.core.auth import require_driver_or_operator_owner

    user = {"user_id": "operator-owner", "roles": ["passenger"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=True)
    assert await require_driver_or_operator_owner(user=user, session=session) == user
    assert session.calls[0][1] == {"user_id": "operator-owner"}


@pytest.mark.asyncio
async def test_driver_or_operator_owner_dependency_keeps_driver_access():
    from app.core.auth import require_driver_or_operator_owner

    user = {"user_id": "driver-1", "roles": ["driver"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=False)
    assert await require_driver_or_operator_owner(user=user, session=session) == user
    assert session.calls == []


@pytest.mark.asyncio
async def test_operator_owner_or_admin_dependency_keeps_admin_access():
    from app.core.auth import require_operator_owner_or_admin

    user = {"user_id": "admin-1", "roles": ["admin"], "account_status": "active"}
    session = OperatorOwnerSession(is_owner=False)
    assert await require_operator_owner_or_admin(user=user, session=session) == user
    assert session.calls == []
