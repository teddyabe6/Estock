#!/usr/bin/env bash
# Check that a backup can be put back, or put it back.
#
#   ./restore.sh --check backups/db-20261215-230000.dump
#       Restores it into a scratch database beside the live one, counts what
#       is in it, and removes the scratch database. Changes nothing live.
#       Do this once the server is up, and every few months after, with a
#       copy you keep somewhere other than this server.
#
#   ./restore.sh backups/db-20261215-230000.dump [backups/uploads-20261215-230000.tar.gz]
#       Replaces the live database, and the uploaded files if given, with the
#       backup. Everything recorded since that backup is lost. The API, the
#       worker and the backups stop while it runs, and start again after.
#
# Run it on the server, with the stack up, as root (sudo): the backups are
# readable by root only.
set -euo pipefail
cd "$(dirname "$0")"

check=false
if [ "${1:-}" = "--check" ]; then
  check=true
  shift
fi
dump="${1:?Name the database backup, for example backups/db-20261215-230000.dump}"
files="${2:-}"
[ -f "$dump" ] || { echo "No such file: $dump" >&2; exit 1; }
[ -z "$files" ] || [ -f "$files" ] || { echo "No such file: $files" >&2; exit 1; }

in_db() { docker compose exec -T db "$@"; }

count() {
  in_db psql -U suqe -d "$1" -At -v ON_ERROR_STOP=1 -c "$2"
}

if $check; then
  scratch=suqe_restore_check
  in_db dropdb -U suqe --if-exists "$scratch"
  in_db createdb -U suqe "$scratch"
  in_db pg_restore -U suqe --no-owner --no-privileges --exit-on-error -d "$scratch" < "$dump"
  echo "In $dump:"
  echo "  shops     $(count "$scratch" 'select count(*) from tenants')"
  echo "  people    $(count "$scratch" 'select count(*) from users')"
  echo "  products  $(count "$scratch" 'select count(*) from products')"
  echo "  sales     $(count "$scratch" 'select count(*) from sales')"
  echo "  migration $(count "$scratch" 'select version_num from alembic_version')"
  in_db dropdb -U suqe "$scratch"
  echo "It restores. Nothing live was changed."
  exit 0
fi

echo "This replaces the live database with $dump${files:+ and the uploaded files with $files}."
echo "Everything recorded since that backup is lost."
read -r -p "Type RESTORE to go on: " answer
[ "$answer" = "RESTORE" ] || { echo "Nothing was changed."; exit 1; }

docker compose stop api worker backup
in_db dropdb -U suqe --force suqe
in_db createdb -U suqe suqe
in_db pg_restore -U suqe --no-owner --no-privileges --exit-on-error -d suqe < "$dump"
if [ -n "$files" ]; then
  # Read here (backups are root's alone) and unpacked as the API's own user.
  docker compose run --rm -T --no-deps --entrypoint sh api -c \
    "find /app/var/uploads -mindepth 1 -delete && tar -xzf - -C /app/var/uploads" < "$files"
fi
docker compose up -d api worker backup
echo "Restored from $dump. The API applies any newer migrations as it starts."
