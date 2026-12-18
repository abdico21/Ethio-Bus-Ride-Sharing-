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
