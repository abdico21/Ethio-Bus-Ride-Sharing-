"""Provider-neutral SMS boundary. Delivery is disabled until a reviewed adapter is configured."""
from dataclasses import dataclass
from typing import Protocol


@dataclass(frozen=True)
class SmsResult:
    status: str
    provider_reference: str | None = None


class SmsProvider(Protocol):
    async def send(self, *, to: str, body: str, idempotency_key: str) -> SmsResult:
        """Send one message without logging recipient, body, or credentials."""


class DisabledSmsProvider:
    async def send(self, *, to: str, body: str, idempotency_key: str) -> SmsResult:
        return SmsResult(status="disabled")


async def send_transactional_sms(
    *,
    to: str,
    body: str,
    idempotency_key: str,
    provider: SmsProvider | None = None,
) -> SmsResult:
    """Fail closed by default; callers should retain in-app notification fallback."""
    if not to.strip() or not body.strip() or not idempotency_key.strip():
        raise ValueError("Recipient, message and idempotency key are required")
    active_provider = provider or DisabledSmsProvider()
    return await active_provider.send(
        to=to.strip(),
        body=body.strip(),
        idempotency_key=idempotency_key.strip(),
    )
