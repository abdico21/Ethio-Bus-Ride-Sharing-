#!/usr/bin/env python3
"""Patch the generated staging Operator Android project for Supabase email confirmation deep links."""
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
dart = root / "apps/operator_app/lib/main.dart"
source = dart.read_text(encoding="utf-8")

old_color = "const brandGreen = Color(0xff0F6F3A);"
new_color = old_color + "\nconst operatorAuthRedirectUrl = 'et.ethiobus.staging.operator://auth-callback';"
if "operatorAuthRedirectUrl" not in source:
    if source.count(old_color) != 1:
        raise SystemExit("Could not safely locate the Operator app theme constant.")
    source = source.replace(old_color, new_color, 1)

old_signup = "await Supabase.instance.client.auth.signUp(email: email.text.trim(), password: password.text);"
new_signup = """await Supabase.instance.client.auth.signUp(
        email: email.text.trim(),
        password: password.text,
        emailRedirectTo: operatorAuthRedirectUrl,
      );"""
if "emailRedirectTo: operatorAuthRedirectUrl" not in source:
    if source.count(old_signup) != 1:
        raise SystemExit("Could not safely locate the Operator sign-up call.")
    source = source.replace(old_signup, new_signup, 1)
dart.write_text(source, encoding="utf-8")

manifest = root / "apps/operator_app/android/app/src/main/AndroidManifest.xml"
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

already_configured = any(
    item.get(f"{{{android_ns}}}scheme") == "et.ethiobus.staging.operator"
    and item.get(f"{{{android_ns}}}host") == "auth-callback"
    for item in activity.findall("./intent-filter/data")
)
if not already_configured:
    intent = ET.SubElement(activity, "intent-filter")
    ET.SubElement(intent, "action", {f"{{{android_ns}}}name": "android.intent.action.VIEW"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.DEFAULT"})
    ET.SubElement(intent, "category", {f"{{{android_ns}}}name": "android.intent.category.BROWSABLE"})
    ET.SubElement(intent, "data", {
        f"{{{android_ns}}}scheme": "et.ethiobus.staging.operator",
        f"{{{android_ns}}}host": "auth-callback",
    })
tree.write(manifest, encoding="utf-8", xml_declaration=True)
print("Configured Supabase email redirect and Android deep-link callback.")
