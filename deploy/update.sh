#!/usr/bin/env bash
# The newest Suqe on this server: a backup first, then the new code, built,
# started and checked.
#
#   sudo bash /opt/suqe/deploy/update.sh
#
# Shops can go on selling: the site is away for less than a minute while the
# new one starts, and a phone keeps any sale made then and sends it after.
# The settings, the data and the address stay as they are.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

[ "$(id -u)" -eq 0 ] || { echo "Put sudo in front:  sudo bash $0" >&2; exit 1; }
[ -f .env ] || { echo "Suqe is not set up here yet:  sudo bash $PWD/setup.sh" >&2; exit 1; }

echo "A backup of what is there now:"
docker compose exec -T backup sh /backup.sh < /dev/null || {
  echo "The backup did not work, so nothing was updated. Is Suqe running?  docker compose ps" >&2
  exit 1
}

echo
echo "The newest code:"
git -C .. pull --ff-only || {
  echo "The newest code could not be fetched, so nothing was updated." >&2
  exit 1
}

exec bash ./setup.sh --keep
