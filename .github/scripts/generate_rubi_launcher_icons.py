#!/usr/bin/env python3
"""Generate standard and round Rubi launcher mipmaps from the approved source PNG."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image

if len(sys.argv) != 3:
    raise SystemExit("Usage: generate_rubi_launcher_icons.py SOURCE.png ANDROID_RES_DIR")

source = Path(sys.argv[1])
res_dir = Path(sys.argv[2])
if not source.is_file():
    raise SystemExit(f"Approved launcher source not found: {source}")

try:
    from PIL import Image
except ImportError as exc:
    raise SystemExit("Pillow is required to generate Android launcher mipmaps.") from exc

with Image.open(source) as opened:
    if opened.format != "PNG" or opened.size != (512, 512):
        raise SystemExit(f"Expected approved 512x512 PNG, got {opened.format} {opened.size}.")
    image = opened.convert("RGBA")

density_sizes = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}

for density, size in density_sizes.items():
    directory = res_dir / f"mipmap-{density}"
    directory.mkdir(parents=True, exist_ok=True)
    resized = image.resize((size, size), Image.Resampling.LANCZOS)
    for filename in ("ic_launcher.png", "ic_launcher_round.png"):
        resized.save(directory / filename, format="PNG", optimize=True)

print("Generated standard and round launcher mipmaps from the unchanged approved Rubi artwork.")
