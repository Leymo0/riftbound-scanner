"""Run after `flutter create --platforms=android .` to finish the Android setup:
camera + internet permissions, app name, minimum Android version, ML Kit shrink rules."""
import os
import pathlib
import re

root = pathlib.Path(__file__).resolve().parent.parent
app = root / "android" / "app"

# 1. Manifest: permissions + app name
manifest = app / "src" / "main" / "AndroidManifest.xml"
m = manifest.read_text()
perms = (
    '    <uses-permission android:name="android.permission.CAMERA"/>\n'
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
)
if "android.permission.CAMERA" not in m:
    m = m.replace("<application", perms + "    <application", 1)
m = re.sub(r'android:label="[^"]*"', 'android:label="Riftbound Scanner"', m, count=1)
manifest.write_text(m)

# 2. Minimum Android version 23 (Android 6) for camera + ML Kit
for name in ("build.gradle.kts", "build.gradle"):
    f = app / name
    if f.exists():
        g = f.read_text()
        g = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 23", g)
        g = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 23", g)
        f.write_text(g)

# 3. ML Kit ships optional Chinese/Japanese/Korean/Devanagari models we don't use;
#    tell the release shrinker not to fail on their missing classes.
(app / "proguard-rules.pro").write_text(
    "-dontwarn com.google.mlkit.vision.text.chinese.**\n"
    "-dontwarn com.google.mlkit.vision.text.devanagari.**\n"
    "-dontwarn com.google.mlkit.vision.text.japanese.**\n"
    "-dontwarn com.google.mlkit.vision.text.korean.**\n"
    "-keep class com.google.mlkit.** { *; }\n"
)

# 4. Sign with the app's permanent key (from GitHub secrets) so new builds install over old ones.
if os.environ.get("RB_KEYSTORE"):
    for name in ("build.gradle.kts",):
        f = app / name
        if f.exists():
            g = f.read_text()
            block = (
                "    signingConfigs {\n"
                "        create(\"release\") {\n"
                "            storeFile = file(System.getenv(\"RB_KEYSTORE\"))\n"
                "            storePassword = System.getenv(\"RB_KEYSTORE_PASSWORD\")\n"
                "            keyAlias = \"riftbound\"\n"
                "            keyPassword = System.getenv(\"RB_KEYSTORE_PASSWORD\")\n"
                "        }\n"
                "    }\n\n"
            )
            if "signingConfigs {" not in g:
                g = g.replace("    buildTypes {", block + "    buildTypes {", 1)
            g = g.replace('signingConfig = signingConfigs.getByName("debug")',
                          'signingConfig = signingConfigs.getByName("release")')
            f.write_text(g)
            print("Release signing configured")

# 5. The template's sample test refers to a widget this app doesn't have.
t = root / "test" / "widget_test.dart"
if t.exists():
    t.unlink()

print("Android project patched")
