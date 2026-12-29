# shellcheck shell=bash
# Reading and changing deploy/.env, for setup.sh, sms.sh and telegram.sh.

# setting NAME: what deploy/.env says, or nothing.
setting() {
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -n 1 | sed 's/^"\(.*\)"$/\1/'
}

# keep_setting NAME value: put it in deploy/.env, in its place.
keep_setting() (
  umask 077
  if grep "^$1=" .env > /dev/null; then
    NAME="$1" VALUE="$2" awk 'BEGIN { name = ENVIRON["NAME"]; value = ENVIRON["VALUE"] }
      index($0, name "=") == 1 { print name "=" value; next } { print }' .env > .env.new
  else
    { cat .env && printf '%s=%s\n' "$1" "$2"; } > .env.new
  fi
  mv .env.new .env
)
