#!/usr/bin/env python3
"""Configure a generated Flutter Android project to use the staging upload key."""
from pathlib import Path
import re
import sys

app = Path(sys.argv[1])
android = app / "android"
kts = android / "app" / "build.gradle.kts"
groovy = android / "app" / "build.gradle"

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
        s = re.sub(r"(?m)^android\\s*\\{", loader + "android {", s, count=1)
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
        s = re.sub(r"(?m)^android\\s*\\{", "android {\n" + signing, s, count=1)
    s, n = re.subn(r"(?m)^([ \\t]*)signingConfig\\s*=\\s*signingConfigs\\.getByName\\(\\"debug\\"\\)", r'\\1signingConfig = signingConfigs.getByName("stagingRelease")', s, count=1)
    if n == 0:
        s = re.sub(r"(?m)^([ \\t]*)release\\s*\\{", r'\\1release {\n\\1    signingConfig = signingConfigs.getByName("stagingRelease")', s, count=1)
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
        s = re.sub(r"(?m)^android\\s*\\{", "android {\n" + signing, s, count=1)
    s, n = re.subn(r"(?m)^([ \\t]*)signingConfig\\s+signingConfigs\\.debug", r"\\1signingConfig signingConfigs.stagingRelease", s, count=1)
    if n == 0:
        s = re.sub(r"(?m)^([ \\t]*)release\\s*\\{", r"\\1release {\n\\1    signingConfig signingConfigs.stagingRelease", s, count=1)
    p.write_text(s)
else:
    raise SystemExit(f"No generated Android app Gradle file found under {android / 'app'}")

print(f"Configured staging signing in {p}")
