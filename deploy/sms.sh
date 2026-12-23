#!/usr/bin/env bash
# Text messages, through AfroMessage: the code a new shop confirms its phone
# number with, and the code that chooses a forgotten password.
#
#   sudo bash /opt/suqe/deploy/sms.sh        set it up, or change it
#   sudo bash /opt/suqe/deploy/sms.sh off    send no messages from now on
#
# It asks for what AfroMessage gave you and sends one real message to your own
# phone. Only when that has arrived does Suqe start using it: a code that never
# comes would shut every new shop out.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=deploy/settings.sh
. ./settings.sh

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
  local answer=''
  printf '\n  %s%s%s ' "$bold" "$2" "$plain"
  if [ "${3:-}" = hidden ]; then
    IFS= read -rs answer || die "Nobody is there to answer."
    printf '\n'
  else
    IFS= read -r answer || die "Nobody is there to answer."
  fi
  printf -v "$1" '%s' "$(printf '%s' "$answer" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
}

# the_key TEXT: the API key in what was pasted, or nothing when it is not whole.
#
# It is three parts with dots between, the first two beginning with eyJ. With
# nothing showing it is easy to paste it twice, or to have typed something
# before it, and AfroMessage then only says "Invalid token".
the_key() {
  local start signature length
  [[ "$1" =~ .*(eyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.)([A-Za-z0-9_-]+) ]] || return 0
  start="${BASH_REMATCH[1]}" signature="${BASH_REMATCH[2]}"
  # How long the last part is follows from how it was signed, which the first
  # part says: with HS256, HS384 or HS512.
  case "$start" in
    eyJhbGciOiJIUzI1NiJ9.*) length=43 ;;
    eyJhbGciOiJIUzM4NCJ9.*) length=64 ;;
    eyJhbGciOiJIUzUxMiJ9.*) length=86 ;;
    *) length=${#signature} ;;
  esac
  [ "${#signature}" -ge "$length" ] || return 0
  printf '%s' "$start${signature:0:length}"
}

[ "$(id -u)" -eq 0 ] || die "Put sudo in front:  sudo bash $0"
domain="$(setting DOMAIN)"
api="$(docker compose ps -q --status running api 2> /dev/null || true)"
[ -n "$domain" ] && [ -n "$api" ] || die "Suqe is not running here." "Set it up first:  sudo bash $PWD/setup.sh"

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

if [ "${1:-}" = off ]; then
  keep_setting SMS_PROVIDER log
  restart
  note "${green}Text messages are off.${plain} New shops sign up without a code, and whoever"
  note "forgets a password is told to call your support number."
  exit 0
fi

printf '\n%sText messages, through AfroMessage%s\n\n' "$bold" "$plain"
note "You need these from your account at afromessage.com. In the menu there:"
note "    API KEYS → Manage API Keys     the long text under \"API KEY\""
note "    IDENTIFIERS                    the ID of the number your messages go out from"
note "and, once AfroMessage has approved one, your sender name: what people see"
note "instead of that number."

pasted='' token='' identifier='' sender='' phone='' arrived=''
while true; do
  ask pasted "API key (nothing shows: paste it once, then press Enter):" hidden
  token="$(the_key "$pasted")"
  if [ -z "$token" ]; then
    note "That is not a whole API key. It is long, about 230 characters, and takes two"
    note "lines on AfroMessage's page: select all of it, from eyJ to the very end."
    continue
  fi
  note "Got it: ${#token} characters, ending in ${token: -4}."

  ask identifier "Identifier ID (Enter if you have none):"
  [[ "$identifier" =~ ^[A-Za-z0-9_-]*$ ]] || { note "An identifier has only letters, numbers and dashes."; continue; }
  note "A name that is not approved yet makes AfroMessage refuse every message."
  ask sender "Sender name, if it is approved (Enter if not):"
  [[ "$sender" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ || -z "$sender" ]] || { note "A sender name has only letters, numbers and spaces."; continue; }
  ask phone "Your own mobile number, to try it (09… or 07…):"

  printf '\n'
  if SMS_PROVIDER=afromessage AFROMESSAGE_TOKEN="$token" AFROMESSAGE_IDENTIFIER_ID="$identifier" AFROMESSAGE_SENDER_NAME="$sender" \
    docker exec -e SMS_PROVIDER -e AFROMESSAGE_TOKEN -e AFROMESSAGE_IDENTIFIER_ID -e AFROMESSAGE_SENDER_NAME "$api" \
    python -m app.manage test-sms --to "$phone" 2>&1 < /dev/null | sed 's/^/  /'; then
    note "Look at your phone. It is the message a new shop gets, with the code 123456."
    while true; do
      ask arrived "Has the message arrived? (yes, or again to change your answers)"
      case "$arrived" in
        [Yy]*) break 2 ;;
        [Aa]*) break ;;
      esac
      note "It can take a few minutes: answer once it is there. If it never comes, ask"
      note "AfroMessage why."
    done
  fi
  note "Nothing was changed. Try again, or press Ctrl and C to stop."
done

keep_setting AFROMESSAGE_TOKEN "$token"
keep_setting AFROMESSAGE_IDENTIFIER_ID "$identifier"
keep_setting AFROMESSAGE_SENDER_NAME "$sender"
keep_setting SMS_PROVIDER afromessage
restart

printf '\n  %s%sText messages are on.%s\n\n' "$bold" "$green" "$plain"
if curl -fs --max-time 10 --resolve "$domain:443:127.0.0.1" "https://$domain/api/v1/auth/register" | grep '"verify_phone": *true' > /dev/null; then
  note "A new shop now confirms its phone number with a code sent by SMS."
else
  note "New shops are not asked for a code yet. Turn that on in the console, under"
  note "Settings: \"verify phone at signup\"."
fi
note "Whoever forgets a password can choose a new one with a code too."
note ""
note "Every message costs money at AfroMessage. When the credit runs out no new shop"
note "can sign up, so keep some there. To stop sending:  sudo bash $PWD/sms.sh off"
note "The settings have changed: keep a new copy of $PWD/.env."
