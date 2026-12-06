from __future__ import annotations

import re

_IDEMPOTENCY_RE = re.compile(r"^[A-Za-z0-9._:-]{8,128}$")
_PROVIDER_RE = re.compile(r"^[a-z][a-z0-9_-]{1,39}$")


def validate_idempotency_key(value: str) -> str:
    value = value.strip()
    if not _IDEMPOTENCY_RE.fullmatch(value):
        raise ValueError("Idempotency-Key must be 8-128 safe ASCII characters")
    return value


def validate_provider_code(value: str) -> str:
    value = value.strip().lower()
    if not _PROVIDER_RE.fullmatch(value):
        raise ValueError("Invalid payment provider code")
    return value
