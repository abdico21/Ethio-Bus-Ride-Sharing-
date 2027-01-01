#!/usr/bin/env python3
"""Apply the approved role-specific Rubi artwork to a staging Android launcher."""
from pathlib import Path
import subprocess
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: apply_staging_app_icon.py <passenger|driver|operator|admin> <app-directory>")

role, app_dir = sys.argv[1:]
sources = {
    "passenger": "assets/app_icons/passenger.jpeg",
    "driver": "assets/app_icons/driver.jpeg",
    "operator": "assets/app_icons/operator.jpeg",
    "admin": "assets/app_icons/admin.jpeg",
}
if role not in sources:
    raise SystemExit(f"Unsupported app role: {role}")

source = Path(sources[role])
root = Path(app_dir) / "android" / "app" / "src" / "main" / "res"
if not source.is_file():
    raise SystemExit(f"Missing approved {role} logo: {source}")
if not root.is_dir():
    raise SystemExit(f"Generated Android resources not found: {root}")

magick = "magick" if subprocess.run(
    ["bash", "-lc", "command -v magick >/dev/null 2>&1"]
).returncode == 0 else "convert"

# Preserve each approved role image; resize proportionally for Android densities.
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
        if not output.is_file() or output.stat().st_size == 0:
            raise SystemExit(f"Launcher icon generation failed: {output}")

# Remove adaptive XML overrides so Android resolves the role-specific PNGs,
# including on launchers requesting the round icon resource.
for folder in root.glob("mipmap-anydpi*"):
    for filename in ("ic_launcher.xml", "ic_launcher_round.xml"):
        override = folder / filename
        if override.exists():
            override.unlink()

print(f"Applied the approved {role} logo to standard and round launcher icons.")
