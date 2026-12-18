#!/usr/bin/env bash
set -Eeuo pipefail

: "${RELEASE_SIGNING_STATUS:=blocked}"
adb wait-for-device

booted=""
for attempt in $(seq 1 60); do
  booted="$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
  if [[ "$booted" == "1" ]]; then
    break
  fi
  sleep 2
done
if [[ "$booted" != "1" ]]; then
  echo "::error::Android 11 emulator did not complete boot within 120 seconds."
  adb devices -l || true
  exit 1
fi

if [[ "$RELEASE_SIGNING_STATUS" == "configured" ]]; then
  APK="build/app/outputs/flutter-apk/app-x86_64-release.apk"
  test -s "$APK"
  APKSIGNER="$(find "$ANDROID_HOME/build-tools" -type f -name apksigner | sort -V | tail -n 1)"
  test -n "$APKSIGNER"
  "$APKSIGNER" verify --verbose "$APK"
  echo "Installing signed x86_64 release split on Android 11."
else
  APK="build/app/outputs/flutter-apk/app-debug.apk"
  test -s "$APK"
  echo "::warning::No release signing secrets configured; Android 11 install test uses the signed debug APK."
fi

adb devices -l
adb shell getprop ro.build.version.release
adb install -r "$APK"
adb logcat -c
adb shell monkey -p com.otdiary.app -c android.intent.category.LAUNCHER 1
sleep 10
adb shell dumpsys activity activities | grep -F "com.otdiary.app"
app_pid="$(adb shell pidof com.otdiary.app | tr -d '\r')"
if [[ -z "$app_pid" ]]; then
  echo "::error::OT Diary process was not running after Android 11 launch."
  adb logcat -d -t 2500 || true
  exit 1
fi
if adb logcat -d -t 2500 | grep -E 'FATAL EXCEPTION|Process: com\.otdiary\.app'; then
  echo "::error::OT Diary crashed during Android 11 launch test."
  exit 1
fi

# Verify Flutter rendered a real app screen, not merely that Android kept
# MainActivity alive behind the black launch window.
adb shell uiautomator dump /sdcard/otdiary-window.xml >/dev/null
ui_dump="$(adb shell cat /sdcard/otdiary-window.xml | tr -d '\r')"
if ! grep -Eq 'OT DIARY|লগইন|Login' <<<"$ui_dump"; then
  echo "::error::OT Diary did not expose expected Flutter UI text after launch."
  echo "$ui_dump"
  adb logcat -d -t 2500 || true
  exit 1
fi
echo "Flutter first-screen UI smoke test passed (PID: $app_pid)."

# Verify PackageManager registered the Android launcher widget provider.
if ! adb shell dumpsys package com.otdiary.app | grep -Fq 'com.otdiary.app.OtSummaryWidget'; then
  echo "::error::OT Diary launcher widget provider is not registered."
  adb shell dumpsys package com.otdiary.app || true
  exit 1
fi
echo "OT Diary launcher widget provider registration test passed."
echo "Android 11 install and launch test passed (PID: $app_pid)."
