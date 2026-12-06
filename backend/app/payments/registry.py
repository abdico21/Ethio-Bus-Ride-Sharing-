from __future__ import annotations

from .contracts import PaymentProvider


class PaymentProviderRegistry:
    """Explicit allow-list of provider adapters and their expected merchant IDs."""

    def __init__(
        self,
        providers: dict[str, PaymentProvider] | None = None,
        expected_merchant_accounts: dict[str, str] | None = None,
    ) -> None:
        self._providers = {k.lower(): v for k, v in (providers or {}).items()}
        self._merchant_accounts = {
            k.lower(): v.strip()
            for k, v in (expected_merchant_accounts or {}).items()
            if isinstance(v, str) and v.strip()
        }

    def get(self, provider: str) -> PaymentProvider | None:
        return self._providers.get(provider.lower())

    def expected_merchant_account(self, provider: str) -> str | None:
        return self._merchant_accounts.get(provider.lower())

    def configured_names(self) -> tuple[str, ...]:
        return tuple(sorted(self._providers))
