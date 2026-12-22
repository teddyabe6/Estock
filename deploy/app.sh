#!/usr/bin/env bash
# The phone app for this server's shops, at https://YOUR-DOMAIN/suqe.apk.
#
#   sudo bash /opt/suqe/deploy/app.sh
#
# setup.sh and update.sh do this too. The app is built by GitHub whenever it
# changes, for nobody in particular (.github/workflows/app.yml). Here it is
# fetched, given this server's address, and signed with this server's own key;
# and phones that have an older one are told that a new one is ready.
#
# The key is made the first time, in deploy/app-key. KEEP A COPY OF THAT FOLDER
# OFF THIS SERVER: a phone takes an update only from the key its app was signed
# with first. Without it no phone can ever be updated again, only start over.
#
# Options:  --quiet   say only what went wrong (setup.sh)
set -euo pipefail
umask 022
cd "$(dirname "${BASH_SOURCE[0]}")"

RELEASE=https://github.com/teddyabe6/Estock/releases/download/app

quiet=false
[ "${1:-}" = "--quiet" ] && quiet=true
say() { $quiet || printf '%s\n' "$*"; }
die() {
  printf '%s\n' "$@" >&2
  exit 1
}

[ "$(id -u)" -eq 0 ] || die "Put sudo in front:  sudo bash $0"
domain="$(sed -n 's/^DOMAIN=//p' .env 2> /dev/null | tail -n 1)"
[ -n "$domain" ] || die "Suqe is not set up here yet:  sudo bash $PWD/setup.sh"
server="https://$domain/api/v1"

# With an app out there and no key, a new key would lock every phone out.
if [ -f app/suqe.apk ] && [ ! -f app-key/suqe-release.jks ]; then
  die "The key that the app was signed with is not in $PWD/app-key." \
    "Put your copy of that folder back, then run this again."
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fetch() { curl -fsSL --connect-timeout 20 --retry 4 --retry-delay 5 --retry-all-errors "$RELEASE/$1" -o "$work/$1"; }
from_json() { sed -n "s/.*\"$1\": *\"\([^\"]*\)\".*/\1/p" "$work/suqe-unsigned.json"; }

say "Looking for the newest app…"
fetch suqe-unsigned.json || die "The app could not be fetched from GitHub. Try again in a few minutes."
version="$(from_json version)"
sum="$(from_json sha256)"
[ -n "$version" ] && [ -n "$sum" ] || die "What GitHub sent does not say which app it is."

# What the app here was made from, not to make the same one again.
made="$sum $server"
if [ -f app/suqe.apk ] && [ "$(cat app/made-from 2> /dev/null)" = "$made" ]; then
  say "Version $version is here already."
else
  say "Fetching version $version…"
  fetch suqe-unsigned.apk || die "The app could not be fetched from GitHub. Try again in a few minutes."
  echo "$sum  $work/suqe-unsigned.apk" | sha256sum -c --quiet - > /dev/null ||
    die "The app did not arrive whole. Run this again."

  say "Signing it for $domain…"
  install -d -m 700 app-key
  docker build -q -t suqe-app-signer app-signer > /dev/null
  docker run --rm --network none -e SERVER="$server" -v "$PWD/app-key:/key" -v "$work:/work" suqe-app-signer \
    > "$work/said" 2> "$work/tools" || die "$(cat "$work/tools")" "The app could not be signed."
  $quiet || cat "$work/said"

  install -d -m 755 app
  install -m 644 "$work/suqe.apk" app/suqe.apk.new
  mv app/suqe.apk.new app/suqe.apk
  echo "$made" > app/made-from
fi

docker compose exec -T api python -m app.manage announce-app --version "$version" --link "https://$domain/suqe.apk" \
  < /dev/null > "$work/said" 2>&1 || die "$(cat "$work/said")" "The app is there, but phones could not be told of it."
$quiet || cat "$work/said"

if ! $quiet; then
  printf '\nThe phone app (version %s) is at:\n\n    https://%s/suqe.apk\n\n' "$version" "$domain"
  printf 'Keep a copy of its key off this server. On your own computer:\n\n    scp -r root@%s:%s/app-key suqe-app-key\n\n' "$domain" "$PWD"
fi
