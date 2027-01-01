#!/usr/bin/env python3
"""Set the unified Rubi app label, permissions, and existing auth deep links."""

from __future__ import annotations

import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ANDROID_NS = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID_NS)
A = lambda name: f"{{{ANDROID_NS}}}{name}"

manifest_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(
    "android/app/src/main/AndroidManifest.xml"
)
if not manifest_path.is_file():
    raise SystemExit(f"Android manifest not found: {manifest_path}")

tree = ET.parse(manifest_path)
root = tree.getroot()
if root.tag != "manifest":
    raise SystemExit("Unexpected Android manifest root element.")

permissions = {
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.CAMERA",
}
existing_permissions = {
    item.get(A("name")) for item in root.findall("uses-permission")
}
for permission in sorted(permissions - existing_permissions):
    application_index = list(root).index(root.find("application"))
    root.insert(application_index, ET.Element("uses-permission", {A("name"): permission}))

application = root.find("application")
if application is None:
    raise SystemExit("Android manifest has no application element.")
application.set(A("label"), "ሩቢ ባስ ራይድ")
application.set(A("icon"), "@mipmap/ic_launcher")
application.set(A("roundIcon"), "@mipmap/ic_launcher_round")

# Use the generated standard and round PNG mipmaps rather than Flutter's
# adaptive XML placeholders, which can override the approved Rubi artwork.
resource_root = manifest_path.parent / "res"
for folder in resource_root.glob("mipmap-anydpi*"):
    for filename in ("ic_launcher.xml", "ic_launcher_round.xml"):
        override = folder / filename
        if override.exists():
            override.unlink()

main_activity = None
for activity in application.findall("activity"):
    for intent_filter in activity.findall("intent-filter"):
        actions = {
            node.get(A("name")) for node in intent_filter.findall("action")
        }
        if "android.intent.action.MAIN" in actions:
            main_activity = activity
            break
    if main_activity is not None:
        break
if main_activity is None:
    raise SystemExit("Could not locate Flutter's MAIN activity.")

existing_schemes = {
    data.get(A("scheme"))
    for intent_filter in main_activity.findall("intent-filter")
    for data in intent_filter.findall("data")
}
callback_schemes = (
    "et.ethiobus.staging.passenger.v3",
    "et.ethiobus.staging.driver",
    "et.ethiobus.staging.operator",
)
for scheme in callback_schemes:
    if scheme in existing_schemes:
        continue
    intent_filter = ET.SubElement(main_activity, "intent-filter")
    ET.SubElement(intent_filter, "action", {A("name"): "android.intent.action.VIEW"})
    ET.SubElement(intent_filter, "category", {A("name"): "android.intent.category.DEFAULT"})
    ET.SubElement(intent_filter, "category", {A("name"): "android.intent.category.BROWSABLE"})
    ET.SubElement(intent_filter, "data", {A("scheme"): scheme})

tree.write(manifest_path, encoding="utf-8", xml_declaration=True)
print(f"Patched unified Rubi Android manifest: {manifest_path}")
