#!/usr/bin/env python3
"""Build role-specific, no-bus Ruby launcher icons from the supplied artwork."""
from pathlib import Path
import subprocess
import sys
import tempfile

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
    raise SystemExit(f"Missing supplied logo file: {source}")
if not root.is_dir():
    raise SystemExit(f"Generated Android resources not found: {root}")

magick = "magick" if subprocess.run(
    ["bash", "-lc", "command -v magick >/dev/null 2>&1"]
).returncode == 0 else "convert"

# Keep the original Ruby emblem, Amharic wordmark, and role-coloured footer.
# Replace only the central bus photograph with a clean Ruby-cyan panel and a
# distinct role symbol. The source JPEGs remain unchanged in the repository.
symbols = {
    "passenger": """
      <path d="M512 535 C455 535 414 580 414 635 C414 710 512 755 512 755
               C512 755 610 710 610 635 C610 580 569 535 512 535 Z"
            fill="none" stroke="#D71920" stroke-width="22" stroke-linejoin="round"/>
      <circle cx="512" cy="625" r="32" fill="none" stroke="#D4A72C" stroke-width="18"/>
      <path d="M350 700 C390 675 405 670 430 665 M674 700 C634 675 619 670 594 665"
            fill="none" stroke="#08AFC4" stroke-width="15" stroke-linecap="round"/>
    """,
    "driver": """
      <circle cx="512" cy="630" r="112" fill="none" stroke="#D71920" stroke-width="24"/>
      <circle cx="512" cy="630" r="27" fill="none" stroke="#D4A72C" stroke-width="18"/>
      <path d="M512 603 L512 525 M488 642 L425 690 M536 642 L599 690"
            fill="none" stroke="#08AFC4" stroke-width="22" stroke-linecap="round"/>
      <path d="M425 690 Q512 735 599 690" fill="none" stroke="#D71920" stroke-width="18" stroke-linecap="round"/>
    """,
    "operator": """
      <path d="M512 630 L405 560 M512 630 L619 560 M512 630 L405 700 M512 630 L619 700"
            fill="none" stroke="#08AFC4" stroke-width="20" stroke-linecap="round"/>
      <circle cx="512" cy="630" r="43" fill="#D71920" stroke="#D4A72C" stroke-width="14"/>
      <circle cx="395" cy="550" r="34" fill="#D4A72C" stroke="#D71920" stroke-width="12"/>
      <circle cx="629" cy="550" r="34" fill="#D4A72C" stroke="#D71920" stroke-width="12"/>
      <circle cx="395" cy="710" r="34" fill="#D4A72C" stroke="#D71920" stroke-width="12"/>
      <circle cx="629" cy="710" r="34" fill="#D4A72C" stroke="#D71920" stroke-width="12"/>
    """,
    "admin": """
      <path d="M512 520 L625 565 L610 665 Q590 720 512 755 Q434 720 414 665 L399 565 Z"
            fill="none" stroke="#D71920" stroke-width="24" stroke-linejoin="round"/>
      <path d="M460 635 L495 670 L568 590" fill="none" stroke="#08AFC4"
            stroke-width="24" stroke-linecap="round" stroke-linejoin="round"/>
      <path d="M512 520 L512 755" fill="none" stroke="#D4A72C" stroke-width="8" opacity=".9"/>
    """,
}

svg = f"""<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="panel" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#EAFBFF"/>
      <stop offset="1" stop-color="#BDECF5"/>
    </linearGradient>
  </defs>
  <rect x="0" y="500" width="1024" height="258" fill="url(#panel)"/>
  <path d="M0 520 Q250 490 512 520 T1024 520" fill="none" stroke="#08AFC4" stroke-width="7" opacity=".35"/>
  <path d="M0 742 Q250 770 512 742 T1024 742" fill="none" stroke="#D4A72C" stroke-width="7" opacity=".65"/>
  {symbols[role]}
</svg>
"""

with tempfile.TemporaryDirectory(prefix="ethio-bus-icon-") as temp:
    temp_dir = Path(temp)
    overlay = temp_dir / f"{role}-no-bus-overlay.svg"
    prepared = temp_dir / f"{role}-no-bus.png"
    overlay.write_text(svg, encoding="utf-8")
    subprocess.run(
        [magick, str(source), str(overlay), "-compose", "over", "-composite", str(prepared)],
        check=True,
    )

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
            [magick, str(prepared), "-resize", f"{pixels}x{pixels}", "-strip", f"PNG32:{output}"],
            check=True,
        )

# Remove Flutter's default adaptive-icon XML so Android uses the generated
# role-specific density bitmaps consistently.
adaptive = root / "mipmap-anydpi-v26" / "ic_launcher.xml"
if adaptive.exists():
    adaptive.unlink()

print(f"Applied the {role} no-bus Ruby launcher icon from {source}.")
