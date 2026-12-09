#!/usr/bin/env python3
"""Disable only Android's release lint task for Passenger's upstream image_picker parser crash.

Flutter's own analyzer still runs in CI. This is a build-only workaround; it does not
change application source or runtime behavior.
"""
from pathlib import Path
import sys

app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "apps/passenger_app/android/app")
candidates = list(app_dir.glob("build.gradle")) + list(app_dir.glob("build.gradle.kts"))
if len(candidates) != 1:
    raise SystemExit(f"Expected one Android app Gradle file under {app_dir}; found {len(candidates)}")
path = candidates[0]
source = path.read_text()
if "checkReleaseBuilds" not in source:
    source += """
// CI workaround: image_picker_android currently triggers an upstream Android lint parser crash.
// Dart/Flutter static analysis remains enabled in the Flutter CI workflow.
android {
    lint {
        checkReleaseBuilds = false
    }
}
"""
    path.write_text(source)
print("Configured Passenger release build to skip the failing Android lint task.")
