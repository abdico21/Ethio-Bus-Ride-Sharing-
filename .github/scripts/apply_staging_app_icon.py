#!/usr/bin/env python3
"""Apply the unchanged approved full-brand Rubi artwork to every staging launcher."""
from pathlib import Path
import subprocess
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: apply_staging_app_icon.py <passenger|driver|operator|admin> <app-directory>")

role, app_dir = sys.argv[1:]
if role not in {"passenger", "driver", "operator", "admin"}:
    raise SystemExit(f"Unsupported app role: {role}")

# One consistent full-brand launcher icon is used by all four standalone apps
# and the unified app. The role remains an argument for matrix validation only.
source = Path("rubi_unified_launcher_icon_512-5.png")
root = Path(app_dir) / "android" / "app" / "src" / "main" / "res"
if not source.is_file():
    raise SystemExit(f"Approved full-brand 512x512 PNG not found: {source}")
if not root.is_dir():
    raise SystemExit(f"Generated Android resources not found: {root}")

has_magick = subprocess.run(
    ["bash", "-lc", "command -v magick >/dev/null 2>&1"]
).returncode == 0
resize_tool = "magick" if has_magick else "convert"
identify_command = ["magick", "identify"] if has_magick else ["identify"]
probe = subprocess.run(
    identify_command + ["-format", "%m %wx%h", str(source)],
    check=True, capture_output=True, text=True,
).stdout.strip()
if probe != "PNG 512x512":
    raise SystemExit(f"Expected approved PNG 512x512 source, got: {probe}")

# Resize the original artwork proportionally; do not recolor, crop, or redraw it.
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
            [resize_tool, str(source), "-resize", f"{pixels}x{pixels}", "-strip", f"PNG32:{output}"],
            check=True,
        )
        if not output.is_file() or output.stat().st_size == 0:
            raise SystemExit(f"Launcher icon generation failed: {output}")

# Remove adaptive XML overrides so Android resolves the approved PNG artwork.
for folder in root.glob("mipmap-anydpi*"):
    for filename in ("ic_launcher.xml", "ic_launcher_round.xml"):
        override = folder / filename
        if override.exists():
            override.unlink()

print(f"Applied the same approved full-brand Rubi icon to {role} standard and round launcher resources.")
