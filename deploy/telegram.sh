#!/usr/bin/env bash
# The evening message: how the day went, on the shop owner's Telegram.
#
#   sudo bash /opt/suqe/deploy/telegram.sh        set it up, or change the bot
#   sudo bash /opt/suqe/deploy/telegram.sh off    send none from now on
#   sudo bash /opt/suqe/deploy/telegram.sh on     send them again
#
# It asks for the key of your bot, which @BotFather on Telegram gives you, and
# asks Telegram whose key that is before anything is changed. Then it starts
# Suqe again, waits until the bot is listening, and has you try it.
# docs/evening-message.md says more.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=deploy/settings.sh
. ./settings.sh
# shellcheck source=deploy/asking.sh
. ./asking.sh

# the_key TEXT: the bot's key in what was pasted, which may be all of what
# @BotFather wrote, or nothing when there is no whole key in it.
the_key() {
  local bot secret
  [[ "$1" =~ ([0-9]{5,20}):([A-Za-z0-9_-]{30,}) ]] || return 0
  bot="${BASH_REMATCH[1]}" secret="${BASH_REMATCH[2]}"
  # Pasted twice, the second begins where the first ends.
  [[ "$1" != *"$bot:$secret:"* ]] || secret="${secret%"$bot"}"
  printf '%s:%s' "$bot" "$secret"
}

# whose KEY: the bot's username, as Telegram says it, in $bot. Otherwise false,
# with the reason in $said.
bot='' said=''
whose() {
  if said="$(TELEGRAM_BOT_TOKEN="$1" docker exec -e TELEGRAM_BOT_TOKEN "$api" \
    python -m app.manage check-telegram 2>&1 < /dev/null)"; then
    bot="${said##*$'\n'}"
  else
    return 1
  fi
}

# Start again, and wait until the bot listens: the worker does that, by itself.
listen() {
  local since until
  since="$(date -u +%FT%TZ)"
  restart
  note "Waiting for the bot to listen…"
  until=$((SECONDS + 120))
  until said="$(docker compose exec -T api python -m app.manage check-telegram --worker-after "$since" 2>&1 < /dev/null)"; do
    [ $SECONDS -lt $until ] ||
      die "The bot does not listen yet: ${said##*$'\n'}" "See why:  sudo docker compose logs --tail 30 worker"
    sleep 2
  done
}

on_the_server
key="$(setting TELEGRAM_BOT_TOKEN)" kept="$(setting TELEGRAM_BOT_TOKEN_OFF)"

if [ "${1:-}" = off ]; then
  [ -n "$key" ] || die "The evening message is off already."
  keep_setting TELEGRAM_BOT_TOKEN_OFF "$key"
  keep_setting TELEGRAM_BOT_TOKEN ""
  restart
  note "${green}The evening message is off.${plain} The bot answers nobody, and the app says it is"
  note "not ready. Whoever connected their Telegram stays connected for when you turn"
  note "it on again:  sudo bash $PWD/telegram.sh on"
  exit 0
fi

if [ "${1:-}" = on ]; then
  [ -z "$key" ] || die "The evening message is on already."
  [ -n "$kept" ] || die "There is no bot here yet." "Set it up first:  sudo bash $PWD/telegram.sh"
  whose "$kept" || die "$said" "With a new key from @BotFather:  sudo bash $PWD/telegram.sh"
  new="$kept"
else
  printf '\n%sThe evening message, on Telegram%s\n\n' "$bold" "$plain"
  note "It comes from a bot of your own, which is free and takes two minutes to make."
  note "On this computer open  https://web.telegram.org  and sign in. Then:"
  note ""
  note "    1. Find  @BotFather  (with the blue tick) and press Start."
  note "    2. Write  /newbot"
  note "    3. It asks for a name, which people see:       ሱቄ"
  note "    4. It asks for a username, in English letters and ending in  bot:"
  note "       for example  suqe_et_bot"
  note "       This one can never be changed. Not sure of your name yet? Take any"
  note "       for now: while only you use the bot, making another one later and"
  note "       running this again costs nothing."
  note "    5. It answers with a key, like  1234567890:AAH…  Copy it."
  note ""
  note "Whoever has the key can write as your bot: show it to nobody."

  was="${key:-$kept}" pasted='' new='' sure=''
  while true; do
    ask pasted "The key (nothing shows: paste it, then press Enter):" hidden
    new="$(the_key "$pasted")"
    if [ -z "$new" ]; then
      note "That is not a whole key. It is a number, a colon and about 35 letters, all in"
      note "one line. Copy @BotFather's whole message if that is easier."
      continue
    fi
    if ! whose "$new"; then
      note "${red}$said${plain}"
      if [[ "$said" == *"know this key"* ]]; then
        note "Take it once more from @BotFather:  /mybots, then your bot, then API Token."
      else
        note "The key may be right: this server does not get through to Telegram just now."
        note "Wait a few minutes."
      fi
      note "Nothing was changed. Try again, or press Ctrl and C to stop."
      continue
    fi
    note "${green}Telegram knows it: @$bot${plain}"
    # Another bot may not write to those who pressed Start in the first one.
    if [ -n "$was" ] && [ "${was%%:*}" != "${new%%:*}" ]; then
      note ""
      note "This is another bot than the one Suqe has now. Everybody who gets the evening"
      note "message has to connect their Telegram again, to this one."
      ask sure "Use it all the same? (yes or no)"
      case "$sure" in [Yy]*) ;; *) note "Nothing was changed."; exit 0 ;; esac
    fi
    break
  done
fi

keep_setting TELEGRAM_BOT_TOKEN "$new"
[ -z "$kept" ] || keep_setting TELEGRAM_BOT_TOKEN_OFF ""
listen

printf '\n'
note "Now try it. On your phone open  ${bold}https://t.me/$bot${plain}  and press Start."
answer=''
while true; do
  ask answer "Did it answer? (yes or no)"
  case "$answer" in
    [Yy]*) break ;;
    [Nn]*)
      note "The server reaches Telegram, and Telegram knows the bot. So look at the phone:"
      note "does Telegram open other chats there? At times it does not work in Ethiopia"
      note "without a VPN. Is it @$bot that you wrote to? Press Start once more."
      ;;
  esac
done

printf '\n  %s%sThe evening message is ready.%s\n\n' "$bold" "$green" "$plain"
note "In the app:  More › Evening message › Connect Telegram.  Each owner does that"
note "once, and reads every evening at 20:00 (2:00 at night) how the day went."
note "Your console shows whether the bot works, under Settings."
note ""
note "To stop it:  sudo bash $PWD/telegram.sh off"
note "The settings have changed: keep a new copy of $PWD/.env."
