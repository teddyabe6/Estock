#!/usr/bin/env bash
# Runs every phone test on a 360-wide phone three ways — the keyboard up;
# the keyboard up with big text; big text alone — and lists each line of
# code whose layout runs off the bottom or the side of the screen.
#
# Some tests fail in these settings for other reasons (what they tap is off
# a screen this small); only running off the screen is counted here.
#
#   cd mobile && tool/layout_audit.sh      or      make test-mobile-layout
set -u
cd "$(dirname "$0")/.."
status=0
for setting in keyboard keyboard-bigtext bigtext; do
  log=$(mktemp)
  flutter test --dart-define=LAYOUT_AUDIT="$setting" >"$log" 2>&1
  lines=$(tr '\r' '\n' <"$log")
  rm -f "$log"
  count=$(grep -c 'overflowed by' <<<"$lines")
  if [ "$count" -eq 0 ]; then
    echo "$setting: everything fits"
    continue
  fi
  status=1
  echo "$setting: $count place(s) run off the screen"
  grep -A4 'overflowed by' <<<"$lines" \
    | grep -oE 'lib/[a-z_/]+\.dart:[0-9]+' | sort | uniq -c | sort -rn
done
exit $status
