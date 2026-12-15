#!/bin/sh
# A backup of the database and of the uploaded files, into /backups
# (deploy/backups/ on the server).
#
#   backup.sh          one backup, now
#   backup.sh --loop   one now, then one every BACKUP_EVERY_SECONDS (a day)
#
# The backup service in docker-compose.yml runs it with --loop. For one now:
#   docker compose exec backup sh /backup.sh
#
# Each file is written under a temporary name and renamed once complete, and
# the dump must read back before it counts, so a half-made backup never
# replaces a good one. Backups older than BACKUP_KEEP_DAYS are deleted.
set -u
# Every shop's records and password hashes are in here: readable by root only.
umask 077

keep_days="${BACKUP_KEEP_DAYS:-14}"
every="${BACKUP_EVERY_SECONDS:-86400}"
out=/backups

backup_once() {
  stamp="$(date -u +%Y%m%d-%H%M%S)"
  db="$out/db-$stamp.dump"
  files="$out/uploads-$stamp.tar.gz"

  pg_dump --format=custom --no-owner --no-privileges --file="$db.part" || return 1
  # A dump that cannot be read back is not a backup.
  pg_restore --list "$db.part" > /dev/null || { echo "the dump does not read back" >&2; return 1; }
  mv "$db.part" "$db" || return 1

  tar -czf "$files.part" -C /uploads . || return 1
  mv "$files.part" "$files" || return 1

  find "$out" -maxdepth 1 \( -name 'db-*.dump' -o -name 'uploads-*.tar.gz' \) \
    -mtime +"$keep_days" -delete
  # Left by a run that died part way.
  find "$out" -maxdepth 1 -name '*.part' -mmin +600 -delete

  echo "backup $stamp: database $(du -h "$db" | cut -f1), files $(du -h "$files" | cut -f1)"
}

if [ "${1:-}" = "--loop" ]; then
  while true; do
    backup_once || echo "backup failed; trying again in $every seconds" >&2
    sleep "$every"
  done
else
  backup_once
fi
