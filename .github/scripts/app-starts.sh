#!/usr/bin/env bash
# On an Android emulator: does the app, as a server would hand it out, install,
# start, know its server, and take an update? (.github/workflows/app.yml)
#
#   app-starts.sh FIRST.apk UPDATE.apk SCREENSHOT-FOLDER
set -euo pipefail
app=et.suqe.app
mkdir -p "$3"

adb install "$1"
adb shell monkey -p "$app" -c android.intent.category.LAUNCHER 1 > /dev/null

# What is on the screen, as a screen reader would be told. The first time,
# asking is what makes the app begin to say.
screen() {
  adb shell uiautomator dump /sdcard/screen.xml > /dev/null 2>&1 || true
  adb shell cat /sdcard/screen.xml 2> /dev/null | grep -o '\(text\|content-desc\)="[^"]\+"' || true
}
for _ in $(seq 1 30); do
  said="$(screen)"
  if grep -q 'Sign in' <<< "$said"; then break; fi
  sleep 2
done
adb exec-out screencap -p > "$3/sign-in.png"
printf 'On the screen:\n%s\n' "$said"
adb shell pidof "$app" > /dev/null || { echo "The app is not running."; adb logcat -d -t 200; exit 1; }
grep -q 'Sign in' <<< "$said" || { echo "The app did not come to its sign-in page."; adb logcat -d -t 200; exit 1; }
if grep -qi 'server' <<< "$said"; then
  echo "The app asks for a server: the address put into it was not read."
  exit 1
fi

# Signed with the same key a second time: a phone takes it over the first.
adb install -r "$2"
echo "It installs, starts, knows its server, and takes an update."
