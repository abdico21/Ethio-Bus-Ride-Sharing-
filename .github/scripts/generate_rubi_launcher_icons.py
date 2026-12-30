#!/usr/bin/env python3
"""Render Rubi unified Android launcher mipmaps from the maintained SVG artwork."""
from __future__ import annotations
import sys
from pathlib import Path
try:
    import cairosvg
    from PIL import Image
except ImportError as exc:
    raise SystemExit("CairoSVG and Pillow are required to render launcher icons.") from exc
if len(sys.argv) != 3:
    raise SystemExit("Usage: generate_rubi_launcher_icons.py SOURCE.svg ANDROID_RES_DIR")
source, res_dir = Path(sys.argv[1]), Path(sys.argv[2])
if not source.is_file():
    raise SystemExit(f"Rubi launcher SVG not found: {source}")
density_sizes = {"mdpi":48,"hdpi":72,"xhdpi":96,"xxhdpi":144,"xxxhdpi":192}
for density, size in density_sizes.items():
    directory = res_dir / f"mipmap-{density}"
    directory.mkdir(parents=True, exist_ok=True)
    png = cairosvg.svg2png(url=str(source), output_width=size, output_height=size)
    from io import BytesIO
    with Image.open(BytesIO(png)) as opened:
        image = opened.convert("RGBA")
        for filename in ("ic_launcher.png", "ic_launcher_round.png"):
            image.save(directory / filename, format="PNG", optimize=True)
print("Generated standard and round Rubi launcher mipmaps from the new SVG icon artwork.")
