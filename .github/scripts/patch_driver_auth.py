#!/usr/bin/env python3
"""Configure the Driver staging Supabase email-confirmation deep link."""
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
dart = root / "apps/driver_app/lib/main.dart"
source = dart.read_text(encoding="utf-8")
if "driverAuthRedirectUrl" not in source:
    raise SystemExit("Driver auth redirect constant is missing.")
if "emailRedirectTo: driverAuthRedirectUrl" not in source:
    raise SystemExit("Driver sign-up does not use its explicit email redirect.")

manifest = root / "apps/driver_app/android/app/src/main/AndroidManifest.xml"
if not manifest.exists():
    raise SystemExit("Flutter-generated AndroidManifest.xml is missing.")

android_ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", android_ns)
tree = ET.parse(manifest)
xml_root = tree.getroot()

# Driver live trip sharing is foreground-only; request precise and approximate
# location access without introducing background tracking permission.
for permission in ("android.permission.ACCESS_COARSE_LOCATION", "android.permission.ACCESS_FINE_LOCATION"):
    present = any(
        node.get(f"{{{android_ns}}}name") == permission
        for node in xml_root.findall("./uses-permission")
    )
    if not present:
        xml_root.insert(0, ET.Element("uses-permission", {f"{{{android_ns}}}name": permission}))

activity = next(
    (node for node in xml_root.findall(".//activity")
     if node.get(f"{{{android_ns}}}name", "").endswith("MainActivity")),
    None,
)
if activity is None:
    raise SystemExit("Could not find Flutter MainActivity in AndroidManifest.xml.")

scheme = "et.ethiobus.staging.driver"
host = "auth-callback"
configured = any(
    item.get(f"{{{android_ns}}}scheme") == scheme
    and item.get(f"{{{android_ns}}}host") == host
    for item in activity.findall("./intent-filter/data")
)
if not configured:
    intent = ET.SubElement(activity, "intent-filter")
    ET.SubElement(intent, "action", {f"{{{android_ns}}}name": "android.intent.action.VIEW"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.DEFAULT"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.BROWSABLE"})
    ET.SubElement(intent, "data", {
        f"{{{android_ns}}}scheme": scheme,
        f"{{{android_ns}}}host": host,
    })
tree.write(manifest, encoding="utf-8", xml_declaration=True)
print("Configured Driver Supabase email redirect and Android deep-link callback.")
