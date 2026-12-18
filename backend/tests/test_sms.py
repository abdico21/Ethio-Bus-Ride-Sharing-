import pytest

from app.notifications.sms import SmsResult, send_transactional_sms


@pytest.mark.asyncio
async def test_sms_is_disabled_when_no_provider_is_configured():
    result = await send_transactional_sms(
        to="+251911000000",
        body="Your booking request was received.",
        idempotency_key="call-center-request-123",
    )
    assert result == SmsResult(status="disabled")


@pytest.mark.asyncio
async def test_sms_uses_injected_provider_without_exposing_message():
    class FakeProvider:
        def __init__(self):
            self.calls = []

        async def send(self, *, to, body, idempotency_key):
            self.calls.append((to, body, idempotency_key))
            return SmsResult(status="accepted", provider_reference="mock-1")

    provider = FakeProvider()
    result = await send_transactional_sms(
        to="+251911000000",
        body="Your booking request was received.",
        idempotency_key="request-123",
        provider=provider,
    )
    assert result.status == "accepted"
    assert provider.calls == [("+251911000000", "Your booking request was received.", "request-123")]


@pytest.mark.asyncio
async def test_sms_rejects_missing_idempotency_key():
    with pytest.raises(ValueError):
        await send_transactional_sms(to="+251911000000", body="Hello", idempotency_key=" ")
