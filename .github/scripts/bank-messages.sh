#!/usr/bin/env bash
# On an Android emulator: does a phone read the bank's messages as the server
# does? (.github/workflows/app.yml)
#
#   bank-messages.sh TESTS.apk
#
# Android's own patterns and JSON are not quite Java's, so the tests that passed
# on a computer are run again here.
set -euo pipefail

adb install -r "$1"
said="$(adb shell am instrument -w et.suqe.bank_messages.test/androidx.test.runner.AndroidJUnitRunner)"
echo "$said"
grep -q '^OK (' <<< "$said"
