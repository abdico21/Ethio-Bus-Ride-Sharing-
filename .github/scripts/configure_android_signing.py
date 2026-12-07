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
    pattern = r"(?m)^android[ \t]*\{"
    updated, count = re.subn(pattern, lambda m: m.group(0) + "\n" + block, source, count=1)
    if count != 1:
        raise SystemExit("Could not locate the generated android { block")
    return updated

def insert_before_android_open(source, block):
    pattern = r"(?m)^android[ \\t]*\\{"
    updated, count = re.subn(pattern, lambda m: block + m.group(0), source, count=1)
    if count != 1:
        raise SystemExit("Could not locate the generated android { block")
    return updated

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
            storePassword = stagingKeystoreProperties["storePassword"] as String
        }
    }

"""
    if 'create("stagingRelease")' not in s:
        s = insert_after_android_open(s, signing)
    if 'signingConfig = signingConfigs.getByName("stagingRelease")' not in s:
        s, count = re.subn(
            r'(?m)^([ \t]*)signingConfig[ \t]*=[ \t]*signingConfigs\.getByName\("debug"\)',
            r'\1signingConfig = signingConfigs.getByName("stagingRelease")',
            s, count=1
        )
        if count == 0:
            s, count = re.subn(
                r"(?m)^([ \t]*)release[ \t]*\{",
                r'\1release {' + "\n" + r'\1    signingConfig = signingConfigs.getByName("stagingRelease")',
                s, count=1
            )
        if count == 0:
            raise SystemExit("Could not find the release buildType to attach staging signing")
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
            storePassword stagingKeystoreProperties['storePassword']
        }
    }

"""
    if "stagingRelease" not in s:
        s = insert_after_android_open(s, signing)
    if "signingConfig signingConfigs.stagingRelease" not in s:
        s, count = re.subn(
            r"(?m)^([ \t]*)signingConfig[ \t]+signingConfigs\.debug",
            r"\1signingConfig signingConfigs.stagingRelease",
            s, count=1
        )
        if count == 0:
            s, count = re.subn(
                r"(?m)^([ \t]*)release[ \t]*\{",
                r"\1release {" + "\n" + r"\1    signingConfig signingConfigs.stagingRelease",
                s, count=1
            )
        if count == 0:
            raise SystemExit("Could not find the release buildType to attach staging signing")
    p.write_text(s)
else:
    raise SystemExit(f"No generated Android app Gradle file found under {android / 'app'}")

print(f"Configured staging signing in {p}")
