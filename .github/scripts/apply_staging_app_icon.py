#!/usr/bin/env python3
"""Apply the exact supplied role artwork to generated Android launcher resources."""
from pathlib import Path
import subprocess
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: apply_staging_app_icon.py <passenger|driver|operator|admin> <app-directory>")

role, app_dir = sys.argv[1:]
sources = {
    "operator": "assets/app_icons/operator.jpeg",
    "driver": "assets/app_icons/driver.jpeg",
    "passenger": "assets/app_icons/passenger.jpeg",
    "admin": "assets/app_icons/admin.jpeg",
}
if role not in sources:
    raise SystemExit(f"Unsupported app role: {role}")

source = Path(sources[role])
root = Path(app_dir) / "android" / "app" / "src" / "main" / "res"
if not source.is_file():
    raise SystemExit(f"Missing supplied logo file: {source}")
if not root.is_dir():
    raise SystemExit(f"Generated Android resources not found: {root}")

magick = "magick" if subprocess.run(["bash", "-lc", "command -v magick >/dev/null 2>&1"]).returncode == 0 else "convert"
# The source artwork is square. Resize proportionally to Android's standard
# launcher density dimensions; do not redraw, recolor, or crop the supplied art.
for density, pixels in {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}.items():
    folder = root / density
    folder.mkdir(parents=True, exist_ok=True)
    output = folder / "ic_launcher.png"
    subprocess.run(
        [magick, str(source), "-resize", f"{pixels}x{pixels}", "-strip", f"PNG32:{output}"],
        check=True,
    )

# Remove Flutter's default adaptive-icon XML so Android resolves the custom
# density-specific bitmap resources above instead of the stock Flutter artwork.
adaptive = root / "mipmap-anydpi-v26" / "ic_launcher.xml"
if adaptive.exists():
    adaptive.unlink()

print(f"Applied {source} to {role} launcher icon resources.")
