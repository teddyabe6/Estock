#!/usr/bin/env bash
# The phone app for this server's shops, at https://YOUR-DOMAIN/suqe.apk, and
# the owner's app, which reads the bank's messages as well, at /suqe-owner.apk
# (docs/payment-check.md).
#
#   sudo bash /opt/suqe/deploy/app.sh
#
# setup.sh and update.sh do this too. The apps are built by GitHub whenever they
# change, for nobody in particular (.github/workflows/app.yml). Here they are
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
[ -n "$version" ] && [ -n "$(from_json sha256)" ] || die "What GitHub sent does not say which app it is."
apps=(suqe)
# Not there when what GitHub has is from before there was one.
[ -z "$(from_json owner_sha256)" ] || apps+=(suqe-owner)

# What the app here was made from, not to make the same one again.
sum_of() { if [ "$1" = suqe ]; then from_json sha256; else from_json owner_sha256; fi; }
made_from() { if [ "$1" = suqe ]; then echo app/made-from; else echo app/owner-made-from; fi; }
is_here() { [ -f "app/$1.apk" ] && [ "$(cat "$(made_from "$1")" 2> /dev/null)" = "$(sum_of "$1") $server" ]; }

new=()
for app in "${apps[@]}"; do is_here "$app" || new+=("$app"); done
if [ ${#new[@]} -eq 0 ]; then
  say "Version $version is here already."
else
  say "Fetching version $version…"
  for app in "${new[@]}"; do
    fetch "$app-unsigned.apk" || die "The app could not be fetched from GitHub. Try again in a few minutes."
    echo "$(sum_of "$app")  $work/$app-unsigned.apk" | sha256sum -c --quiet - > /dev/null 2>&1 ||
      die "The app did not arrive whole. Run this again."
  done

  say "Signing it for $domain…"
  install -d -m 700 app-key
  docker build -q -t suqe-app-signer app-signer > /dev/null
  for app in "${new[@]}"; do
    docker run --rm --network none -e SERVER="$server" -e APP="$app" \
      -v "$PWD/app-key:/key" -v "$work:/work" suqe-app-signer \
      > "$work/said" 2> "$work/tools" || die "$(cat "$work/tools")" "The app could not be signed."
    $quiet || cat "$work/said"
  done

  # Both, or neither: phones are told of one version.
  install -d -m 755 app
  for app in "${new[@]}"; do install -m 644 "$work/$app.apk" "app/$app.apk.new"; done
  for app in "${new[@]}"; do
    mv "app/$app.apk.new" "app/$app.apk"
    echo "$(sum_of "$app") $server" > "$(made_from "$app")"
  done
fi

link=(--link "https://$domain/suqe.apk")
[ ! -f app/suqe-owner.apk ] || link+=(--owner-link "https://$domain/suqe-owner.apk")
docker compose exec -T api python -m app.manage announce-app --version "$version" "${link[@]}" \
  < /dev/null > "$work/said" 2>&1 || die "$(cat "$work/said")" "The app is there, but phones could not be told of it."
$quiet || cat "$work/said"

if ! $quiet; then
  printf '\nThe phone app (version %s) is at:\n\n    https://%s/suqe.apk\n\n' "$version" "$domain"
  if [ -f app/suqe-owner.apk ]; then
    printf 'The one that reads the bank'"'"'s messages, for the phone of a shop'"'"'s owner, is at:\n\n'
    printf '    https://%s/suqe-owner.apk\n\nOwners find it in the app, under More, Payment check.\n\n' "$domain"
  fi
  printf 'Keep a copy of the key off this server. On your own computer:\n\n    scp -r root@%s:%s/app-key suqe-app-key\n\n' "$domain" "$PWD"
fi
