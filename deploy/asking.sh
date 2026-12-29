# shellcheck shell=bash
# What sms.sh and telegram.sh share: saying things, asking for them, and
# starting Suqe again with the new settings. settings.sh comes before it.

# shellcheck disable=SC2034  # The scripts use them.
if [ -t 1 ]; then bold=$'\e[1m' green=$'\e[32m' red=$'\e[31m' plain=$'\e[0m'; else bold='' green='' red='' plain=''; fi
note() { printf '  %s\n' "$*"; }
die() {
  printf '\n  %s%s%s\n' "$red" "$1" "$plain" >&2
  shift
  [ $# -eq 0 ] || printf '    %s\n' "$@" >&2
  exit 1
}

# ask NAME "question": what was typed, without the spaces a paste brings.
# With "hidden" after it, nothing shows, as for a password.
ask() {
  # Named so that NAME can be anything: one of these would hide it.
  local _typed='' _rest=''
  printf '\n  %s%s%s ' "$bold" "$2" "$plain"
  if [ "${3:-}" = hidden ]; then
    IFS= read -rs _typed || die "Nobody is there to answer."
    # Several lines pasted at once: all of them, with none left over to answer
    # the next question.
    if [ -t 0 ]; then
      while IFS= read -rs -t 0.2 _rest; do _typed+=" $_rest"; done
      _typed+=" $_rest"
    fi
    printf '\n'
  else
    IFS= read -r _typed || die "Nobody is there to answer."
  fi
  printf -v "$1" '%s' "$(printf '%s' "$_typed" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
}

# Only on the server, and only once Suqe runs there. Sets $domain and $api.
on_the_server() {
  [ "$(id -u)" -eq 0 ] || die "Put sudo in front:  sudo bash $0"
  domain="$(setting DOMAIN)"
  api="$(docker compose ps -q --status running api 2> /dev/null || true)"
  [ -n "$domain" ] && [ -n "$api" ] || die "Suqe is not running here." "Set it up first:  sudo bash $PWD/setup.sh"
}

# Start again with the new settings, and wait until it answers.
restart() {
  local until=$((SECONDS + 180))
  note "Starting Suqe again with the new settings…"
  docker compose up -d > /dev/null 2>&1 || die "Suqe did not start again." "See why:  sudo docker compose logs api"
  until curl -fs -o /dev/null --max-time 10 --resolve "$domain:443:127.0.0.1" "https://$domain/health/ready"; do
    [ $SECONDS -lt $until ] || die "Suqe does not answer yet." "See why:  sudo docker compose logs api"
    sleep 2
  done
}
