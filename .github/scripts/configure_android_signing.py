#!/usr/bin/env python3
"""Configure a generated Flutter Android project to use the staging upload key."""
from pathlib import Path
import re
import sys

app = Path(sys.argv[1])
android = app / "android"
kts = android / "app" / "build.gradle.kts"
groovy = android / "app" / "build.gradle"


def insert_after_android_open(source, block):
    marker = "android {"
    idx = source.find(marker)
    if idx < 0:
        raise SystemExit("Could not locate the generated android { block")
    pos = idx + len(marker)
    return source[:pos] + "\n" + block + source[pos:]


def insert_before_android_open(source, block):
    marker = "android {"
    idx = source.find(marker)
    if idx < 0:
        raise SystemExit("Could not locate the generated android { block")
    return source[:idx] + block + source[idx:]


if kts.exists():
    p = kts
    s = p.read_text()
    if "import java.util.Properties" not in s:
        s = "import java.util.Properties\n\n" + s

    loader = """
val stagingKeystoreProperties = Properties()
val stagingKeystorePropertiesFile = rootProject.file("key.properties")
require(stagingKeystorePropertiesFile.exists()) { "Missing Android staging key.properties" }
stagingKeystorePropertiesFile.inputStream().use { stagingKeystoreProperties.load(it) }

"""
    if "stagingKeystoreProperties" not in s:
        s = insert_before_android_open(s, loader)

    signing = """
    signingConfigs {
        create("stagingRelease") {
            keyAlias = stagingKeystoreProperties["keyAlias"] as String
            keyPassword = stagingKeystoreProperties["keyPassword"] as String
            storeFile = file(stagingKeystoreProperties["storeFile"] as String)
            storeType = "PKCS12"
            storePassword = stagingKeystoreProperties["storePassword"] as String
        }
    }

"""
    if 'create("stagingRelease")' not in s:
        s = insert_after_android_open(s, signing)

    assignment = 'signingConfig = signingConfigs.getByName("stagingRelease")'
    if assignment not in s:
        # Replace any existing release signing assignment, not only the
        # generated debug default. Otherwise Flutter may keep a stale JKS path.
        s, count = re.subn(
            r'(?m)^([ \t]*)signingConfig[ \t]*=[ \t]*[^\\n]+
        if count == 0:
            release_open = r'(?m)^([ \t]*)(?:release|getByName\("release"\)|create\("release"\))[ \t]*\{'
            s, count = re.subn(
                release_open,
                lambda m: m.group(0) + "\n" + m.group(1) + "    " + assignment,
                s,
                count=1,
            )
        if count == 0:
            build_types = """
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("stagingRelease")
        }
    }

"""
            s = insert_after_android_open(s, build_types)

    p.write_text(s)

elif groovy.exists():
    p = groovy
    s = p.read_text()
    loader = """
def stagingKeystoreProperties = new Properties()
def stagingKeystorePropertiesFile = rootProject.file('key.properties')
if (!stagingKeystorePropertiesFile.exists()) {
    throw new GradleException('Missing Android staging key.properties')
}
stagingKeystoreProperties.load(new FileInputStream(stagingKeystorePropertiesFile))

"""
    if "stagingKeystoreProperties" not in s:
        s = loader + s

    signing = """
    signingConfigs {
        stagingRelease {
            keyAlias stagingKeystoreProperties['keyAlias']
            keyPassword stagingKeystoreProperties['keyPassword']
            storeFile file(stagingKeystoreProperties['storeFile'])
            storeType 'PKCS12'
            storePassword stagingKeystoreProperties['storePassword']
        }
    }

"""
    if "stagingRelease" not in s:
        s = insert_after_android_open(s, signing)

    assignment = "signingConfig signingConfigs.stagingRelease"
    if assignment not in s:
        # Replace any existing release signing assignment, not only debug.
        s, count = re.subn(
            r"(?m)^([ \t]*)signingConfig[ \t]+[^\\n]+$",
            r"\1" + assignment,
            s,
            count=1,
        )
        if count == 0:
            release_open = r"(?m)^([ \t]*)(?:release|getByName\(['\"]release['\"]\)|create\(['\"]release['\"]\))[ \t]*\{"
            s, count = re.subn(
                release_open,
                lambda m: m.group(0) + "\n" + m.group(1) + "    " + assignment,
                s,
                count=1,
            )
        if count == 0:
            build_types = """
    buildTypes {
        release {
            signingConfig signingConfigs.stagingRelease
        }
    }

"""
            s = insert_after_android_open(s, build_types)

    p.write_text(s)

else:
    raise SystemExit(f"No generated Android app Gradle file found under {android / 'app'}")

print(f"Configured staging signing in {p}")
,
            r'\1' + assignment,
            s,
            count=1,
        )
        if count == 0:
            release_open = r'(?m)^([ \t]*)(?:release|getByName\("release"\)|create\("release"\))[ \t]*\{'
            s, count = re.subn(
                release_open,
                lambda m: m.group(0) + "\n" + m.group(1) + "    " + assignment,
                s,
                count=1,
            )
        if count == 0:
            build_types = """
    buildTypes {
        getByName("release") {
            signingConfig = signingConfigs.getByName("stagingRelease")
        }
    }

"""
            s = insert_after_android_open(s, build_types)

    p.write_text(s)

elif groovy.exists():
    p = groovy
    s = p.read_text()
    loader = """
def stagingKeystoreProperties = new Properties()
def stagingKeystorePropertiesFile = rootProject.file('key.properties')
if (!stagingKeystorePropertiesFile.exists()) {
    throw new GradleException('Missing Android staging key.properties')
}
stagingKeystoreProperties.load(new FileInputStream(stagingKeystorePropertiesFile))

"""
    if "stagingKeystoreProperties" not in s:
        s = loader + s

    signing = """
    signingConfigs {
        stagingRelease {
            keyAlias stagingKeystoreProperties['keyAlias']
            keyPassword stagingKeystoreProperties['keyPassword']
            storeFile file(stagingKeystoreProperties['storeFile'])
            storeType 'PKCS12'
            storePassword stagingKeystoreProperties['storePassword']
        }
    }

"""
    if "stagingRelease" not in s:
        s = insert_after_android_open(s, signing)

    assignment = "signingConfig signingConfigs.stagingRelease"
    if assignment not in s:
        s, count = re.subn(
            r"(?m)^([ \t]*)signingConfig[ \t]+signingConfigs\.debug",
            r"\1" + assignment,
            s,
            count=1,
        )
        if count == 0:
            release_open = r"(?m)^([ \t]*)(?:release|getByName\(['\"]release['\"]\)|create\(['\"]release['\"]\))[ \t]*\{"
            s, count = re.subn(
                release_open,
                lambda m: m.group(0) + "\n" + m.group(1) + "    " + assignment,
                s,
                count=1,
            )
        if count == 0:
            build_types = """
    buildTypes {
        release {
            signingConfig signingConfigs.stagingRelease
        }
    }

"""
            s = insert_after_android_open(s, build_types)

    p.write_text(s)

else:
    raise SystemExit(f"No generated Android app Gradle file found under {android / 'app'}")

print(f"Configured staging signing in {p}")
