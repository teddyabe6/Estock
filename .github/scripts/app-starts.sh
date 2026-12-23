#!/usr/bin/env bash
# On an Android emulator: does the app, as a server would hand it out, install,
# start, know its server, and take an update? (.github/workflows/app.yml)
#
#   app-starts.sh BARE.apk FIRST.apk UPDATE.apk SCREENSHOT-FOLDER
#
# BARE has no server in it; FIRST and UPDATE are signed as a server signs them.
set -euo pipefail
app=et.suqe.app
# What stands under the server field, which only an app without one shows.
asks='Where Suqe runs'
screens="$4"
mkdir -p "$screens"

fail() {
  echo "$1"
  adb logcat -d -t 200
  exit 1
}

# What is on the screen, as a screen reader would be told. The first time,
# asking is what makes the app begin to say.
screen() {
  adb shell uiautomator dump /sdcard/screen.xml > /dev/null 2>&1 || true
  adb shell cat /sdcard/screen.xml 2> /dev/null | grep -o '\(text\|content-desc\)="[^"]\+"' || true
}

# An emulator's own home screen can be too slow to wake, and a box saying that
# it isn't responding then covers the app. Close that box; never one about the
# app, which is what this is here to find.
close_others() {
  local box left top right bottom
  grep -q "isn't responding" <<< "$said" || return 0
  ! grep -q "Suqe isn't responding" <<< "$said" || fail "The app does not respond."
  box="$(adb shell cat /sdcard/screen.xml | tr '>' '\n' |
    sed -n 's/.*text="Close app".*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')"
  [ -n "$box" ] || return 0
  read -r left top right bottom <<< "$box"
  echo "Closing a box that is not the app's: $(head -n 1 <<< "$said")"
  adb shell input tap $(((left + right) / 2)) $(((top + bottom) / 2))
}

# open APK NAME: install it, start it, and wait for its sign-in page.
said=''
open() {
  adb install "$1"
  adb shell monkey -p "$app" -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
  for _ in $(seq 1 30); do
    said="$(screen)"
    if grep -q '"Sign in"' <<< "$said"; then break; fi
    close_others
    sleep 2
  done
  adb exec-out screencap -p > "$screens/$2.png"
  printf '\nOn the screen (%s):\n%s\n\n' "$2" "$said"
  adb shell pidof "$app" > /dev/null || fail "The app is not running."
  grep -q '"Sign in"' <<< "$said" || fail "The app did not come to its sign-in page."
}

# With no server in it the app has to ask for one. If this did not show, the
# next one not asking would prove nothing.
open "$1" sign-in-without-a-server
grep -q "$asks" <<< "$said" || fail "An app with no server in it did not ask for one."
adb uninstall "$app"

open "$2" sign-in
! grep -q "$asks" <<< "$said" || fail "The app asks for a server: the address put into it was not read."

# Signed with the same key a second time: a phone takes it over the first.
adb install -r "$3"
echo "It installs, starts, knows its server, and takes an update."
