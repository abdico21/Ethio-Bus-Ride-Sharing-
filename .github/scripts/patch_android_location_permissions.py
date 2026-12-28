#!/usr/bin/env python3
"""Add and verify the Android location permissions required by Geolocator.

The staging workflow generates Android projects with `flutter create`, so
these permissions must be applied after project generation and before build.
Only foreground location is requested; background tracking is intentionally
not enabled.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ANDROID_NS = "http://schemas.android.com/apk/res/android"
REQUIRED = (
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
)


def patch_manifest(path: Path) -> None:
    if not path.is_file():
        raise SystemExit(f"::error::Android manifest not found: {path}")
    content = path.read_text(encoding="utf-8")
    opening = re.search(r"<manifest\b[^>]*>", content)
    if opening is None:
        raise SystemExit(f"::error::Could not find manifest root in {path}")

    missing = [
        permission for permission in REQUIRED
        if not re.search(
            rf"<uses-permission\b[^>]*android:name=[\"']{re.escape(permission)}[\"']",
            content,
        )
    ]
    if missing:
        declarations = "".join(
            f'\n    <uses-permission android:name="{permission}" />'
            for permission in missing
        )
        content = content[:opening.end()] + declarations + content[opening.end():]
        path.write_text(content, encoding="utf-8")

    # Fail closed: verify both declarations are present exactly once.
    for permission in REQUIRED:
        count = len(re.findall(
            rf"<uses-permission\b[^>]*android:name=[\"']{re.escape(permission)}[\"']",
            content,
        ))
        if count != 1:
            raise SystemExit(
                f"::error::Expected exactly one {permission} declaration in {path}; found {count}"
            )
    print(f"Verified foreground location permissions in {path}")


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: patch_android_location_permissions.py <android-app-directory>")
    app_dir = Path(sys.argv[1])
    patch_manifest(app_dir / "src/main/AndroidManifest.xml")


if __name__ == "__main__":
    main()
