#!/usr/bin/env python3
"""Validate ARB locale coverage and interpolation placeholders for all mobile apps."""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

APPS = ("passenger_app", "driver_app", "operator_app", "admin_app")
LOCALES = ("en", "am", "om", "ti", "so", "aa")
PLACEHOLDER = re.compile(r"\{([A-Za-z_][A-Za-z0-9_]*)")


def message_keys(data: dict) -> set[str]:
    return {key for key in data if not key.startswith("@") and not key.startswith("&&")}


def placeholders(value: object) -> set[str]:
    if not isinstance(value, str):
        return set()
    return set(PLACEHOLDER.findall(value))


def main() -> int:
    root = Path(__file__).resolve().parents[1]
    errors: list[str] = []
    checked_files = 0
    checked_messages = 0

    for app in APPS:
        locale_dir = root / "apps" / app / "lib" / "l10n"
        catalogs: dict[str, dict] = {}
        for locale in LOCALES:
            path = locale_dir / f"app_{locale}.arb"
            if not path.is_file():
                errors.append(f"{app}: missing required catalog {path.relative_to(root)}")
                continue
            try:
                catalogs[locale] = json.loads(path.read_text(encoding="utf-8"))
                checked_files += 1
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                errors.append(f"{app}/{locale}: invalid ARB JSON: {exc}")

        if "en" not in catalogs:
            continue

        english = catalogs["en"]
        base_keys = message_keys(english)
        if not base_keys:
            errors.append(f"{app}: English catalog contains no messages")
            continue

        for locale, catalog in catalogs.items():
            keys = message_keys(catalog)
            missing = sorted(base_keys - keys)
            extra = sorted(keys - base_keys)
            if missing:
                errors.append(f"{app}/{locale}: missing keys: {', '.join(missing)}")
            if extra:
                errors.append(f"{app}/{locale}: keys absent from English: {', '.join(extra)}")

            for key in sorted(base_keys & keys):
                checked_messages += 1
                translated = catalog.get(key)
                source = english.get(key)
                if not isinstance(translated, str) or not translated.strip():
                    errors.append(f"{app}/{locale}: '{key}' must be a non-empty string")
                    continue
                expected = placeholders(source)
                actual = placeholders(translated)
                if expected != actual:
                    errors.append(
                        f"{app}/{locale}: '{key}' placeholder mismatch "
                        f"(English={sorted(expected)}, {locale}={sorted(actual)})"
                    )

    print(
        f"Checked {checked_files} ARB catalogs across {len(APPS)} apps; "
        f"compared {checked_messages} localized message entries."
    )
    if errors:
        print(f"Found {len(errors)} localization integrity error(s):")
        for error in errors:
            print(f"::error::{error}")
        return 1

    print("Localization catalog parity and placeholder checks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
