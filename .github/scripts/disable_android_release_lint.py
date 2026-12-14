"""Apply CI-only Android release lint and bounded Gradle settings.

Flutter analysis/tests remain enabled; these settings affect generated Android
build files only and do not change application runtime behavior.
"""
from pathlib import Path
import sys

app_dir = Path(sys.argv[1] if len(sys.argv) > 1 else "apps/passenger_app/android/app")
candidates = list(app_dir.glob("build.gradle")) + list(app_dir.glob("build.gradle.kts"))
if len(candidates) != 1:
    raise SystemExit(f"Expected one Android app Gradle file under {app_dir}; found {len(candidates)}")
gradle_file = candidates[0]
source = gradle_file.read_text()
if "checkReleaseBuilds" not in source:
    source += """
// CI workaround: avoid Android release lint parser crashes in generated plugins.
// Dart/Flutter static analysis remains enabled in the Flutter CI workflow.
android {
    lint {
        checkReleaseBuilds = false
    }
}
"""
    gradle_file.write_text(source)

properties = gradle_file.parent.parent / "gradle.properties"
if not properties.exists():
    raise SystemExit(f"Expected generated Gradle properties file at {properties}")
managed = {
    "org.gradle.jvmargs",
    "org.gradle.workers.max",
    "org.gradle.parallel",
    "kotlin.daemon.jvmargs",
}
existing = properties.read_text().splitlines()
kept = [
    line for line in existing
    if not any(line.strip().startswith(key + "=") for key in managed)
]
kept.extend([
    "org.gradle.jvmargs=-Xmx2g -XX:MaxMetaspaceSize=768m -XX:ReservedCodeCacheSize=256m -Dfile.encoding=UTF-8",
    "org.gradle.workers.max=2",
    "org.gradle.parallel=false",
    "kotlin.daemon.jvmargs=-Xmx512m",
])
properties.write_text("\n".join(kept) + "\n")
print(f"Configured Android release lint workaround and bounded Gradle resources in {app_dir}.")
