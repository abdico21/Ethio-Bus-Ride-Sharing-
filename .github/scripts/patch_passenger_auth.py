#!/usr/bin/env python3
"""Configure the Passenger staging Supabase email-confirmation deep link."""
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
dart = root / "apps/passenger_app/lib/main.dart"
source = dart.read_text(encoding="utf-8")
if "passengerAuthRedirectUrl" not in source:
    raise SystemExit("Passenger auth redirect constant is missing.")
if "emailRedirectTo: passengerAuthRedirectUrl" not in source:
    raise SystemExit("Passenger sign-up does not use its explicit email redirect.")

manifest = root / "apps/passenger_app/android/app/src/main/AndroidManifest.xml"
if not manifest.exists():
    raise SystemExit("Flutter-generated AndroidManifest.xml is missing.")

android_ns = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", android_ns)
tree = ET.parse(manifest)
xml_root = tree.getroot()
activity = next(
    (node for node in xml_root.findall(".//activity")
     if node.get(f"{{{android_ns}}}name", "").endswith("MainActivity")),
    None,
)
if activity is None:
    raise SystemExit("Could not find Flutter MainActivity in AndroidManifest.xml.")

configured = any(
    item.get(f"{{{android_ns}}}scheme") == "et.ethiobus.staging.passenger.v3"
    and item.get(f"{{{android_ns}}}host") == "auth-callback"
    for item in activity.findall("./intent-filter/data")
)
if not configured:
    intent = ET.SubElement(activity, "intent-filter")
    ET.SubElement(intent, "action", {f"{{{android_ns}}}name": "android.intent.action.VIEW"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.DEFAULT"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.BROWSABLE"})
    ET.SubElement(intent, "data", {
        f"{{{android_ns}}}scheme": "et.ethiobus.staging.passenger.v3",
        f"{{{android_ns}}}host": "auth-callback",
    })
tree.write(manifest, encoding="utf-8", xml_declaration=True)
print("Configured Passenger Supabase email redirect and Android deep-link callback.")
