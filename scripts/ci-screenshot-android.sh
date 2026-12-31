#!/bin/bash
# Usage: scripts/ci-screenshot-android.sh <apk> <application id> <png file>
#
# Installs an example app on the running emulator (ANDROID_SERIAL when there is more than one device), launches its
# MainActivity and saves a screenshot. Fails when the app is not running in the focused window or the file is no PNG.
# CYL_SCREENSHOT_WAIT: seconds between launch and screenshot (30), for the first frame and the example's request.
set -euo pipefail
usage="usage: scripts/ci-screenshot-android.sh <apk> <application id> <png file>"
APK=${1:?$usage}
APP=${2:?$usage}
PNG=${3:?$usage}
mkdir -p "$(dirname "$PNG")"
rm -f "$PNG"

adb install -r "$APK"
# No "isn't responding" dialog of another app on top of the example.
adb shell settings put global hide_error_dialogs 1
adb shell am start -W -n "$APP/.MainActivity"
sleep "${CYL_SCREENSHOT_WAIT:-30}"

adb shell pidof "$APP" >/dev/null || { echo "error: $APP is not running" >&2; exit 1; }
focus=$(adb shell dumpsys window | grep mCurrentFocus || true)
case "$focus" in
  *"$APP/"*) ;;
  *) echo "error: $APP does not have the focused window: $focus" >&2; exit 1 ;;
esac
adb exec-out screencap -p > "$PNG"
if [[ $(head -c 4 "$PNG" | od -An -tx1 | tr -d ' \n') != 89504e47 ]]; then
  echo "error: screencap wrote no PNG" >&2
  rm -f "$PNG"
  exit 1
fi
echo "Screenshot: $PNG, $(wc -c < "$PNG") bytes"
