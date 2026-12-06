"""Provider-neutral contracts. Concrete payment vendors must implement all checks server-side."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from typing import Mapping, Protocol


@dataclass(frozen=True)
class CheckoutSession:
    provider_reference: str
    checkout_url: str
    expires_at: datetime | None = None


@dataclass(frozen=True)
class ProviderWebhookEvent:
    provider_event_id: str
    event_type: str
    provider_reference: str


@dataclass(frozen=True)
class VerifiedTransaction:
    provider_reference: str
    status: str
    amount_minor: int
    currency: str
    merchant_account_id: str


class PaymentProvider(Protocol):
    """A provider adapter. Never implement this by trusting callback JSON alone."""

    async def create_checkout(
        self,
        *,
        payment_id: str,
        booking_id: str,
        amount_minor: int,
        currency: str,
        idempotency_key: str,
    ) -> CheckoutSession: ...

    async def verify_webhook(
        self, *, raw_body: bytes, headers: Mapping[str, str]
    ) -> ProviderWebhookEvent:
        """Verify signature against exact raw bytes before parsing the event."""
        ...

    async def lookup_transaction(self, *, provider_reference: str) -> VerifiedTransaction:
        """Query provider server-to-server and validate the configured merchant."""
        ...
