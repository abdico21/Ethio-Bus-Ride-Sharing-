#!/usr/bin/env python3
"""Apply the approved full-brand Rubi artwork to each staging Android launcher."""
from pathlib import Path
import subprocess
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: apply_staging_app_icon.py <passenger|driver|operator|admin> <app-directory>")

role, app_dir = sys.argv[1:]
if role not in {"passenger", "driver", "operator", "admin"}:
    raise SystemExit(f"Unsupported app role: {role}")

# One approved, unchanged full-brand source is shared by all four role apps.
source = Path("apps/rubi_bus_app/assets/brand/rubi_full_brand_icon_512.png")
root = Path(app_dir) / "android" / "app" / "src" / "main" / "res"
if not source.is_file():
    raise SystemExit(f"Approved 512x512 Rubi launcher source not found: {source}")
if not root.is_dir():
    raise SystemExit(f"Generated Android resources not found: {root}")

magick = "magick" if subprocess.run(
    ["bash", "-lc", "command -v magick >/dev/null 2>&1"]
).returncode == 0 else "convert"

# Preserve the artwork; only resize it proportionally for Android density buckets.
for density, pixels in {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}.items():
    folder = root / density
    folder.mkdir(parents=True, exist_ok=True)
    for filename in ("ic_launcher.png", "ic_launcher_round.png"):
        output = folder / filename
        subprocess.run(
            [magick, str(source), "-resize", f"{pixels}x{pixels}", "-strip", f"PNG32:{output}"],
            check=True,
        )

# Remove adaptive XML so Android resolves the newly generated density-specific bitmaps.
adaptive = root / "mipmap-anydpi-v26" / "ic_launcher.xml"
if adaptive.exists():
    adaptive.unlink()

print(f"Applied the unchanged approved Rubi full-brand artwork to {role} launcher icons.")
