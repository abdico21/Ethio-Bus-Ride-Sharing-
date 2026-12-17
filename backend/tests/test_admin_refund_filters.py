import pytest

from app.api.v1.routes import admin


class Result:
    class MappingRows:
        def all(self):
            return []

    def mappings(self):
        return self.MappingRows()


class Session:
    def __init__(self):
        self.calls = []

    async def execute(self, statement, params):
        self.calls.append((str(statement), params))
        return Result()


@pytest.mark.asyncio
@pytest.mark.parametrize("status", [None, "requested"])
async def test_refund_reconciliation_filter_uses_typed_parameter(status):
    session = Session()
    result = await admin.list_refund_reconciliation(
        status, 25, {"user_id": "admin-test"}, session
    )

    sql, params = session.calls[0]
    if status is None:
        assert "where r.status = :status" not in sql
        assert params == {"limit": 25}
    else:
        assert "where r.status = :status" in sql
        assert params == {"limit": 25, "status": status}
    assert result == {"items": [], "limit": 25}
