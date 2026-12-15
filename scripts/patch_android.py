#!/usr/bin/env python3
"""Idempotent Android setup for mobile_app (run by bootstrap_mobile.sh).

Adds: permissions (internet, notifications, exact alarms, boot, location), the tel: package-visibility
query, the flutter_local_notifications receivers, desugaring + minSdk 23 in Gradle.
Usage: patch_android.py <android_dir>
"""
import pathlib
import re
import sys

android = pathlib.Path(sys.argv[1])
manifest = android / "app/src/main/AndroidManifest.xml"
text = manifest.read_text()

perms = [
    "android.permission.INTERNET",
    "android.permission.POST_NOTIFICATIONS",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.VIBRATE",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.RECORD_AUDIO",
]
add = ""
for perm in perms:
    if perm not in text:
        add += f'    <uses-permission android:name="{perm}"/>\n'
if 'android:scheme="tel"' not in text:
    add += ('    <queries>\n        <intent>\n            <action android:name="android.intent.action.VIEW"/>\n'
            '            <data android:scheme="tel"/>\n        </intent>\n    </queries>\n')
if "android.speech.RecognitionService" not in text:  # speech_to_text
    add += '    <queries>\n        <intent>\n            <action android:name="android.speech.RecognitionService"/>\n        </intent>\n    </queries>\n'
if "android.intent.action.TTS_SERVICE" not in text:  # flutter_tts
    add += '    <queries>\n        <intent>\n            <action android:name="android.intent.action.TTS_SERVICE"/>\n        </intent>\n    </queries>\n'
if add:
    text = re.sub(r"(\s*)<application", lambda m: "\n" + add + "    <application", text, count=1)

if "ScheduledNotificationReceiver" not in text:
    receivers = '''
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    '''
    text = text.replace("</application>", receivers + "</application>", 1)

# DEV ONLY: plain http to the dev server. Remove for production and use HTTPS.
if "usesCleartextTraffic" not in text:
    text = text.replace("<application", '<application android:usesCleartextTraffic="true"', 1)
manifest.write_text(text)

for name in ("build.gradle.kts", "build.gradle"):
    f = android / "app" / name
    if not f.exists():
        continue
    g = f.read_text()
    kts = name.endswith(".kts")
    # minSdk 23 (flutter_secure_storage)
    g = re.sub(r"minSdk(Version)?(\s*=)?\s*flutter\.minSdkVersion",
               lambda m: f"minSdk{m.group(1) or ''}{m.group(2) or ''} 23", g)
    # core library desugaring (flutter_local_notifications)
    flag = "isCoreLibraryDesugaringEnabled = true" if kts else "coreLibraryDesugaringEnabled true"
    if "oreLibraryDesugaringEnabled" not in g:
        g = re.sub(r"compileOptions\s*\{", lambda m: m.group(0) + f"\n        {flag}", g, count=1)
    dep = ('coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")' if kts
           else "coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'")
    if "desugar_jdk_libs" not in g:
        if re.search(r"^dependencies\s*\{", g, flags=re.M):
            g = re.sub(r"^dependencies\s*\{", lambda m: m.group(0) + f"\n    {dep}", g, count=1, flags=re.M)
        else:
            g += f"\ndependencies {{\n    {dep}\n}}\n"
    f.write_text(g)
    print(f"patched {f}")
print(f"patched {manifest}")
