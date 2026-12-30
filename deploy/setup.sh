#!/usr/bin/env bash
# Suqe on a new server: from nothing to running, in one go.
#
# Log in to the server and paste this one line:
#
#   curl -fsSL https://raw.githubusercontent.com/teddyabe6/Estock/HEAD/deploy/setup.sh -o setup.sh && sudo bash setup.sh
#
# The server needs plain Ubuntu 24.04 and a public address: a new VPS has both.
# It asks for your domain, an email and your name, then works by itself for
# about ten minutes. It
#
#   1. looks the server over;
#   2. finds out what address Suqe will have, and that it leads here. With no
#      domain yet, it starts on a temporary address of the server's own;
#   3. installs Docker, and closes every port but SSH, 80 and 443;
#   4. writes deploy/.env, with a password and a key it makes up;
#   5. gets the HTTPS certificate;
#   6. builds Suqe and starts it;
#   7. checks that it answers, and that its backup can be read back;
#   8. makes the phone app for this server's shops (app.sh);
#   9. makes you the administrator.
#
# Run it again whenever you like, and if your connection drops: it keeps the
# settings, the secrets and the data, and does what is still missing. That is
# also how a server that started on a temporary address gets its real domain.
# docs/deploy.md says more.
#
# Options:  --keep   ask nothing and change no setting (deploy/update.sh)
#
# The questions can be answered beforehand, to run it with nobody there:
#   sudo SUQE_DOMAIN=suqe.example.et SUQE_EMAIL=you@example.et SUQE_NAME=You bash setup.sh
set -euo pipefail

REPOSITORY="https://github.com/teddyabe6/Estock.git"
HOME_FOLDER=/opt/suqe
LOG=/var/log/suqe-setup.log
# What .env.example says before anybody has filled it in.
NO_DOMAIN=suqe.example.et

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
keep=false
[ "${1:-}" = "--keep" ] && keep=true

# --------------------------------------------------------------------------- #
# Saying what is going on
# --------------------------------------------------------------------------- #

if [ -t 1 ]; then
  bold=$'\e[1m' green=$'\e[32m' yellow=$'\e[33m' red=$'\e[31m' plain=$'\e[0m' tty=true
else
  bold='' green='' yellow='' red='' plain='' tty=false
fi

title() { printf '\n%s%s%s\n' "$bold" "$*" "$plain"; }
note() { printf '  %s\n' "$*"; }
ok() { printf '  %s✓%s %s\n' "$green" "$plain" "$*"; }
warn() { printf '  %s!%s %s\n' "$yellow" "$plain" "$*"; }

# Stop here: what is wrong, then what to do about it.
die() {
  printf '\n  %s✗ %s%s\n' "$red" "$1" "$plain" >&2
  shift
  [ $# -eq 0 ] || printf '    %s\n' "$@" >&2
  printf '\n    Nothing is lost. Put it right and run this again: it carries on from here.\n' >&2
  exit 1
}

# ask NAME "question" [what Enter means]
ask() {
  local answer=''
  { : > /dev/tty; } 2> /dev/null ||
    die "Nobody is there to answer a question." "Run it from a terminal, or answer beforehand (see the top of setup.sh)."
  printf '\n  %s%s%s ' "$bold" "$2" "$plain" > /dev/tty
  IFS= read -r answer < /dev/tty || die "Nobody is there to answer a question."
  answer="$(printf '%s' "$answer" | tr -d '\r' | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  printf -v "$1" '%s' "${answer:-${3:-}}"
}

child=''
# The settings as they were before a new address was tried, if it was left half
# way: they are the ones that work.
settings_back() { [ ! -f "$here/.env.before" ] || mv "$here/.env.before" "$here/.env"; }
stopped() {
  [ -z "$child" ] || kill -- "-$child" 2> /dev/null || true
  settings_back
  printf '\n\n  Stopped. Run it again to carry on from here.\n'
  exit 130
}
trap stopped INT TERM HUP

clock() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }

# attempt "What it is doing" command...: quietly, into the log, with the time
# going by. Says afterwards whether it $worked.
#
# Never "if attempt": bash then stops minding failures inside the command, and
# a step that broke half way would be ticked off.
worked=true
attempt() {
  local what="$1" from=$SECONDS
  shift
  worked=false
  printf '\n=== %s  %s\n' "$(date -u +%FT%TZ)" "$what" >> "$LOG"
  $tty || note "$what…"
  # In a group of its own, so that stopping stops all of it.
  set -m
  ("$@") >> "$LOG" 2>&1 < /dev/null 9>&- &
  child=$!
  set +m
  while kill -0 "$child" 2> /dev/null; do
    ! $tty || printf '\r  · %s… %s' "$what" "$(clock $((SECONDS - from)))"
    sleep 1
  done
  if wait "$child"; then worked=true; fi
  child=''
  ! $tty || printf '\r\e[K'
  ! $worked || ok "$what ($(clock $((SECONDS - from))))"
}

# run "What it is doing" command...: the same, and if it does not work, the end
# of what it said is shown and nothing more is done.
run() {
  attempt "$@"
  if $worked; then return 0; fi
  printf '\n  %s✗ %s: this did not work. The end of what was said:%s\n\n' "$red" "$1" "$plain" >&2
  tail -n 25 "$LOG" | sed 's/^/    /' >&2
  printf '\n    All of it is in %s.\n' "$LOG" >&2
  printf '    Run this again to try once more. If it stops here again, send the lines above to whoever helps you.\n' >&2
  exit 1
}

# --------------------------------------------------------------------------- #
# Can it run here at all?
# --------------------------------------------------------------------------- #

# Pasted into the wrong window, it would set up Docker and a firewall there.
if grep -i microsoft /proc/version > /dev/null; then
  die "This is your own computer (Windows, with WSL), not the server. Nothing was done here." \
    "Log in to the server first:   ssh root@YOUR-SERVER-ADDRESS" \
    "Then paste the same line there."
fi
[ "$(id -u)" -eq 0 ] || die "This has to run as the server's administrator." "Put sudo in front:  sudo bash $0"

# shellcheck source=/dev/null
. /etc/os-release
case "${ID:-}" in
  ubuntu | debian) ;;
  *) die "This is ${PRETTY_NAME:-not Ubuntu}, and Suqe is set up on Ubuntu." \
    "In your provider's panel, reinstall the server with plain Ubuntu 24.04, then log in and start again." ;;
esac
case "$(dpkg --print-architecture)" in
  amd64 | arm64) ;;
  *) die "This server's processor ($(dpkg --print-architecture)) cannot run Suqe." ;;
esac
touch "$LOG"
chmod 600 "$LOG"

# One at a time. If a connection was lost, the one before may still be going in
# a window nobody sees: it is stopped, and this one carries on from there.
LOCK=/run/suqe-setup.lock
exec 9<> "$LOCK"
if ! flock -n 9; then
  printf '\n'
  warn "This is running already, perhaps in a window that lost its connection."
  note "That one is stopped now, and this one carries on from there."
  other="$(cat "$LOCK")"
  kill "$other" 2> /dev/null || true
  # It heeds that once what it waits for is over: a question nobody answers
  # has to be ended too.
  for signal in TERM KILL; do
    pkill "-$signal" -P "$other" 2> /dev/null || true
    if flock -w 8 9; then break; fi
  done
  flock -n 9 || die "The other one does not stop." "Restart the server (sudo reboot), then run this again."
fi
echo $$ > "$LOCK"

export DEBIAN_FRONTEND=noninteractive NEEDRESTART_SUSPEND=1

# A new server updates itself in its first minutes, and nothing else can be
# installed until it is done.
refresh_packages() {
  local try
  for try in $(seq 1 60); do
    apt-get update && return 0
    echo "The list of packages is busy or did not load; trying again ($try)."
    sleep 5
  done
  return 1
}
# If a lost connection stopped an installation half way, that has to be put
# right before anything else can be installed.
install_packages() {
  local options=(-o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
  apt-get "${options[@]}" install -y --no-install-recommends "$@" && return 0
  echo "That did not work. Finishing what was left half way, then trying once more."
  dpkg --force-confdef --force-confold --configure -a || true
  apt-get "${options[@]}" install -y --no-install-recommends --fix-broken "$@"
}

# On its own, as the one line above leaves it: fetch the rest of Suqe, then
# carry on from there.
if [ ! -f "$here/docker-compose.yml" ] || [ ! -f "$here/Caddyfile" ]; then
  title "Suqe"
  if ! command -v git > /dev/null; then
    run "Refreshing the list of packages" refresh_packages
    run "Installing git" install_packages git ca-certificates
  fi
  if [ -d "$HOME_FOLDER/.git" ]; then
    run "Fetching the newest Suqe" git -C "$HOME_FOLDER" pull --ff-only
  else
    run "Fetching Suqe into $HOME_FOLDER" git clone "$REPOSITORY" "$HOME_FOLDER"
  fi
  exec bash "$HOME_FOLDER/deploy/setup.sh" "$@"
fi
cd "$here"
settings_back

# --------------------------------------------------------------------------- #
# 1. This server
# --------------------------------------------------------------------------- #

title "1. This server"

memory=$(awk '/^MemTotal/ {print int($2 / 1024)}' /proc/meminfo)
swap=$(awk '/^SwapTotal/ {print int($2 / 1024)}' /proc/meminfo)
free_disk=$(df --output=avail -BG / | tail -n 1 | tr -dc 0-9)
[ "$memory" -ge 1800 ] || die "This server has only $memory MB of memory." "Suqe needs 2 GB at the very least, and 4 GB to be comfortable."
[ "$free_disk" -ge 10 ] || $keep || die "Only $free_disk GB of disk is free." "Suqe needs 10 GB to install, and room to grow."
ok "$PRETTY_NAME, $(nproc) processors, $(((memory + 512) / 1024)) GB of memory, $free_disk GB of disk free"

# Something else already answering on the web's ports: a control panel, or a
# web server that came with the image.
in_the_way() {
  ss -Hltnp '( sport = :80 or sport = :443 )' 2> /dev/null | grep -v docker-proxy |
    sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | sort -u | paste -sd ' ' -
}
other="$(in_the_way || true)"
[ -z "$other" ] || die "Another program here already answers web visitors: $other." \
  "If you do not need it, turn it off:  sudo systemctl disable --now $other" \
  "If the server came with a control panel (cPanel, Plesk, Webuzo), reinstall it with plain Ubuntu 24.04."

# --------------------------------------------------------------------------- #
# 2. Its address
# --------------------------------------------------------------------------- #

title "2. The address"

# shellcheck source=deploy/settings.sh
. ./settings.sh

private_address() {
  [[ "$1" =~ ^(10\.|127\.|192\.168\.|169\.254\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]]
}

address="$(ip -4 route get 1.1.1.1 2> /dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -n 1)" || true
if [ -z "$address" ] || private_address "$address"; then
  # Behind a router of the provider's: ask outside what address we have.
  outside="$(curl -4fsS --max-time 10 https://api.ipify.org 2> /dev/null || true)"
  [[ "$outside" =~ ^[0-9.]+$ ]] && address="$outside"
fi
[ -n "$address" ] || die "This server has no public address (IPv4)." "Suqe needs one, so that shops can reach it."

# asked NAME A|AAAA: every address a name leads to, as the world sees it. A
# public DNS server is asked, because a server often has its own name down as
# 127.0.1.1, and remembers for a while that a new name was not there.
asked() {
  local kind=1 said
  [ "$2" = A ] || kind=28
  if said="$(curl -fsS --max-time 8 "https://dns.google/resolve?name=$1&type=$2" 2> /dev/null)"; then
    printf '%s' "$said" | tr -d ' \n' | grep -o "\"type\":$kind,[^}]*" | sed -n 's/.*"data":"\([^"]*\)".*/\1/p'
  elif [ "$2" = A ]; then
    getent ahostsv4 "$1" | awk '{print $1}'
  fi | sort -u | paste -sd ' ' - || true
}
leads_here() { [[ " $(asked "$1" A) " == *" $address "* ]]; }

# Names this server has from the start: its provider's, such as
# vmi123456.contaboserver.net, and one that spells out its address.
temporary_names() {
  local name
  for name in "$(hostname -f 2> /dev/null || true)" "$(getent hosts "$address" | awk '{print $2; exit}' || true)" "${address//./-}.sslip.io"; do
    if [[ "$name" == *.*.* ]] && leads_here "$name"; then echo "$name"; fi
  done | awk '!seen[$0]++'
}
is_temporary() {
  [[ "$1" == *.sslip.io || "$1" == *.contaboserver.net || "$1" == "$(hostname -f 2> /dev/null || true)" ]]
}

tidy_name() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's#^[a-z]*://##; s#/.*$##; s/:.*$//; s/\.$//'
}

before="$(setting DOMAIN)"
[ "$before" != "$NO_DOMAIN" ] || before=''
domain='' typed='' next=''
temporary=''
start_temporary() {
  temporary="$(temporary_names)"
  [ -n "$temporary" ] || die "This server has no name of its own to start on." "Get a domain, point it at $address, and run this again."
  domain="$(head -n 1 <<< "$temporary")"
}

# The server's IP, typed where a domain is asked for, means: no domain yet.
is_ip() { [[ "$1" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; }
no_domain_yet() {
  ! is_ip "$1" || note "The phone app needs HTTPS, and that goes with a name rather than a number."
  if [ -n "$before" ]; then
    domain="$before"
    note "Suqe stays at $before for now."
  else
    start_temporary
    note "Suqe starts on a name this server already has. It leads to the same IP."
  fi
}

if $keep; then
  domain="$before"
  [ -n "$domain" ] || die "Suqe is not set up here yet." "Run it without --keep first:  sudo bash $here/setup.sh"
elif [ "${SUQE_DOMAIN:-}" = temporary ] || is_ip "${SUQE_DOMAIN:-}"; then
  start_temporary
elif [ -n "${SUQE_DOMAIN:-}" ]; then
  domain="$(tidy_name "$SUQE_DOMAIN")"
else
  note "This server is at $address."
fi

while [ -z "$domain" ]; do
  if [ -n "$before" ]; then
    note "Suqe is at $before. Press Enter to keep that, or type its new domain."
    ask typed "Domain:" "$before"
  else
    note "What address will shops use? Type your domain, like suqe.et, if you have one."
    note "No domain yet? Just press Enter: Suqe starts on a name this server already has,"
    note "which leads to the same IP. You can give it the real one later."
    ask typed "Domain:"
  fi
  typed="$(tidy_name "$typed")"
  if [ -z "$typed" ] || is_ip "$typed"; then
    no_domain_yet "$typed"
    break
  fi
  if ! [[ "$typed" =~ ^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]$ ]]; then
    warn "\"$typed\" is not a domain. It should look like suqe.et or app.suqe.et."
    continue
  fi
  while [ "$typed" != "$before" ] && ! leads_here "$typed"; do
    now="$(asked "$typed" A)"
    if [ -n "$now" ]; then
      warn "$typed leads to $now, not to this server."
      note "If you use Cloudflare, turn its cloud grey (\"DNS only\") for this name."
    else
      warn "$typed does not lead anywhere yet."
    fi
    note "Where you bought the domain, open its DNS settings and add this record:"
    note ""
    note "    Type:  A        Name:  $typed        Value:  $address"
    note ""
    note "Some ask only for what comes before the domain: \"@\" is the domain itself."
    note "It takes from a few minutes to a few hours to be seen everywhere."
    note "Press Enter to look again, type another domain, or type \"later\" to go on"
    note "without it for now."
    ask next "Domain:"
    next="$(tidy_name "$next")"
    if [ "$next" = later ] || is_ip "$next"; then
      no_domain_yet "$next"
      break
    fi
    typed="${next:-$typed}"
  done
  [ -n "$domain" ] || domain="$typed"
done

if [ "$domain" = "$before" ] || leads_here "$domain"; then
  ok "https://$domain"
else
  warn "As far as it can tell, $domain does not lead to this server ($address). Going on."
fi
# An IPv6 address left over from somewhere else sends visitors, and those who
# give out the certificates, to the wrong server.
for six in $($keep || asked "$domain" AAAA); do
  ip -6 addr show scope global 2> /dev/null | grep -iF "$six" > /dev/null ||
    warn "$domain also has an AAAA record, $six, which is not this server. Remove it from its DNS."
done

email="${SUQE_EMAIL:-$(setting ACME_EMAIL)}"
[ "$email" != "you@example.et" ] || email=''
until [[ "$email" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; do
  ! $keep || die "deploy/.env has no ACME_EMAIL." "Run it without --keep:  sudo bash $here/setup.sh"
  [ -z "$email" ] || warn "\"$email\" is not an email address."
  note "Your email address. You sign in to the console with it, and you are written"
  note "to if the HTTPS certificate ever cannot be renewed."
  ask email "Email:"
done

# --------------------------------------------------------------------------- #
# 3. What it runs on
# --------------------------------------------------------------------------- #

title "3. Docker, the firewall and updates"

add_docker() {
  refresh_packages
  install_packages ca-certificates curl
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL --retry 5 --retry-delay 3 "https://download.docker.com/linux/$ID/gpg" -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/$ID ${UBUNTU_CODENAME:-$VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list
  refresh_packages
  install_packages docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}
docker_runs() {
  docker compose version > /dev/null 2>&1 || return 1
  systemctl enable --now docker >> "$LOG" 2>&1 || true
  docker info > /dev/null 2>&1
}
if ! docker_runs; then
  # Docker's own packages are installed, or finished if they were left half
  # way. One that came from somewhere else is not touched.
  if command -v docker > /dev/null && [ ! -f /etc/apt/sources.list.d/docker.list ]; then
    die "There is a Docker here that does not run, or lacks its Compose plugin." \
      "See docs.docker.com/engine/install/ubuntu, or reinstall the server with plain Ubuntu 24.04."
  fi
  run "Installing Docker" add_docker
  docker_runs || die "Docker is installed but does not start." "See why:  sudo journalctl -u docker -n 30"
fi
ok "Docker $(docker version --format '{{.Server.Version}}')"

# Building the web app needs more memory than running it.
add_swap() {
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
}
if [ $((memory + swap)) -lt 3800 ] && [ ! -e /swapfile ]; then
  run "Adding 2 GB of swap" add_swap
fi

# Every port SSH is really on, or the next login would find the door shut.
ssh_ports() {
  {
    sshd -T 2> /dev/null | awk '$1 == "port" {print $2}'
    ss -Hltnp 2> /dev/null | grep '"sshd' | awk '{n = split($4, a, ":"); print a[n]}'
    ss -Htnp state established 2> /dev/null | grep '"sshd' | awk '{n = split($3, a, ":"); print a[n]}'
  } | grep -x '[0-9]*' | sort -un || true
}
# Nothing but SSH and the web from outside; security fixes put in every night;
# and whoever keeps guessing the server's password shut out for a while.
guard() {
  local port ports
  refresh_packages
  install_packages ufw fail2ban unattended-upgrades
  ports="$(ssh_ports)"
  for port in ${ports:-22} 80 443; do ufw allow "$port/tcp"; done
  ufw allow 443/udp
  ufw --force enable
  printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
  systemctl enable --now fail2ban || echo "fail2ban did not start; going on without it."
}
if ! $keep; then
  run "Closing the other ports, turning on security updates" guard
  ok "Open from outside: SSH ($(ssh_ports | paste -sd ' ' -)), 80 and 443"
fi

# --------------------------------------------------------------------------- #
# 4. Settings
# --------------------------------------------------------------------------- #

title "4. Settings"

random() { head -c "$1" /dev/urandom | base64 -w 0 | tr '+/' '-_' | tr -d '='; }

if [ ! -f .env ]; then
  ! docker volume inspect suqe_db_data > /dev/null 2>&1 ||
    die "There is a Suqe database on this server, but not the settings that open it." \
      "Put your copy of the settings back at $here/.env, then run this again."
  install -m 600 .env.example .env
fi
[ -n "$(setting SECRET_KEY)" ] || keep_setting SECRET_KEY "$(random 48)"
[ -n "$(setting POSTGRES_PASSWORD)" ] || keep_setting POSTGRES_PASSWORD "$(random 24)"
keep_setting ACME_EMAIL "$email"
ok "Kept in $here/.env, which only the administrator can read"

# use_domain NAME: Suqe's address from now on. The one before keeps working, so
# a phone that still has the old app can send what it holds.
use_domain() {
  local one kept=''
  for one in $(setting OLD_DOMAINS) "$(setting DOMAIN)"; do
    [ "$one" = "$1" ] || [ "$one" = "$NO_DOMAIN" ] || [[ " $kept " == *" $one "* ]] || kept="${kept:+$kept }$one"
  done
  keep_setting DOMAIN "$1"
  keep_setting OLD_DOMAINS "\"$kept\""
}

# --------------------------------------------------------------------------- #
# 5. The HTTPS certificate
# --------------------------------------------------------------------------- #

title "5. The HTTPS certificate"

# visit PATH [NAME]: what this server says to a visitor of its address, with a
# certificate a browser would trust. 000: nothing it could trust.
visit() {
  curl -s -o /dev/null -w '%{http_code}' --max-time 15 \
    --resolve "${2:-$domain}:443:127.0.0.1" "https://${2:-$domain}$1" 2> /dev/null || true
}
certified() { [ "$(visit /health "$1")" != "000" ]; }

door_says() { docker compose logs --no-log-prefix caddy 2> /dev/null; }

# certificate NAME SECONDS: start (only) the front door, which asks for one,
# and wait for it. Until Suqe is built, there is nothing behind the door. It
# asks two places, and says "will retry" once both have refused.
certificate() {
  local until=$((SECONDS + $2))
  docker compose up -d --no-deps --force-recreate caddy
  while [ $SECONDS -lt $until ]; do
    if certified "$1"; then return 0; fi
    if door_says | grep '"will retry"' | grep -F "$1" > /dev/null; then return 1; fi
    sleep 3
  done
  return 1
}
# Why not, in the words of whoever refused: the one that gave a reason.
complaint() {
  local said
  said="$(door_says | grep '"level":"error"' | sed -n 's/.*"error":"\(\([^"\\]\|\\.\)*\)".*/\1/p')" || true
  { grep 'urn:ietf' <<< "$said" || printf '%s\n' "$said"; } | head -n 1 | cut -c1-400
}
no_certificate() {
  local why hint
  why="$(complaint)"
  case "$why" in
    *"performing request"* | *"dial tcp"*)
      hint="This server could not reach those who give certificates out. Wait a few minutes. If it goes on:  sudo systemctl restart docker" ;;
    *[Tt]imeout* | *[Rr]efused* | *firewall*)
      hint="The outside world cannot reach ports 80 and 443 here. If your provider's panel has a firewall for this server, let both in." ;;
    *NXDOMAIN* | *"valid A records"* | *"DNS problem"*)
      hint="The domain is not seen everywhere yet, or its record is wrong. It should be: A, $1, $address." ;;
    *rateLimited* | *"too many"*)
      hint="Too many certificates were asked for under this name lately. Wait an hour." ;;
    *) hint="Wait a few minutes. If it stops here again, send this message to whoever helps you." ;;
  esac
  printf '%s\n' "$hint" "What was said: ${why:-nothing so far. It may only need more time.}"
}

# Before the build, so that a wrong DNS record or a closed port shows now and
# not after ten minutes.
if certified "$domain"; then
  ok "https://$domain has one"
elif $keep; then
  warn "https://$domain has no good certificate right now. See:  docker compose logs caddy"
else
  run "Fetching what it needs" docker compose pull -q caddy db backup
  if [ -n "$before" ]; then
    # Suqe is running at another address, and goes on there as if nothing had
    # happened until the new one is ready.
    install -m 600 .env .env.before
    keep_setting OLD_DOMAINS "\"$(setting OLD_DOMAINS) $domain\""
    attempt "Asking for one for $domain" certificate "$domain" 240
    if ! $worked; then
      mapfile -t reasons < <(no_certificate "$domain")
      settings_back
      docker compose up -d --no-deps --force-recreate caddy >> "$LOG" 2>&1 || true
      die "No certificate for $domain. Suqe stays at $before for now." "${reasons[@]}"
    fi
    settings_back
  else
    # With no domain there are two names to try: for one of them they may be
    # out for the week, because so many servers share its ending.
    got=''
    for domain in ${temporary:-$domain}; do
      use_domain "$domain"
      attempt "Asking for one for $domain" certificate "$domain" 240
      if $worked; then got="$domain"; break; fi
      mapfile -t reasons < <(no_certificate "$domain")
      keep_setting DOMAIN "$NO_DOMAIN"
      warn "Not for $domain. ${reasons[1]}"
    done
    [ -n "$got" ] || die "No certificate for $domain." "${reasons[@]}"
  fi
fi
$keep || use_domain "$domain"

# --------------------------------------------------------------------------- #
# 6. Suqe
# --------------------------------------------------------------------------- #

title "6. Suqe itself"

build() {
  docker compose pull -q --ignore-buildable
  # A build that changed nothing should be the same image as before, so that
  # what runs is left running: without the papers it is stamped with, and not
  # twice for the worker, which is the API's own image.
  BUILDX_NO_DEFAULT_ATTESTATIONS=1 BUILDKIT_PROGRESS=plain docker compose build --pull api web
}
# reread SERVICE FILE-IN-IT FILE-HERE: a container goes on with the file it
# started with. When an update brings another, it is started afresh.
reread() {
  docker compose exec -T "$1" cat "$2" 2> /dev/null | cmp -s - "$3" ||
    docker compose up -d --no-deps --force-recreate "$1"
}
start() {
  if docker compose up -d --remove-orphans; then
    reread caddy /etc/caddy/Caddyfile Caddyfile
    reread backup /backup.sh backup.sh
    return 0
  fi
  docker compose ps -a
  docker compose logs --tail 20 db api
  return 1
}
docker image inspect suqe-web:latest > /dev/null 2>&1 ||
  note "The first time takes about ten minutes. Leave this window open."
run "Building it" build
run "Starting it" start

# --------------------------------------------------------------------------- #
# 7. Does it work?
# --------------------------------------------------------------------------- #

title "7. A check"

answers() {
  local until=$((SECONDS + 240))
  while [ $SECONDS -lt $until ]; do
    if [ "$(visit /health/ready)$(visit /sign-in)$(visit /guide)" = 200200200 ]; then return 0; fi
    sleep 3
  done
  echo "ready $(visit /health/ready), sign-in $(visit /sign-in), guide $(visit /guide)"
  docker compose ps -a
  docker compose logs --tail 15 caddy web api
  return 1
}
run "Waiting for https://$domain to answer" answers

backup_reads_back() {
  local newest
  docker compose exec -T backup sh /backup.sh
  newest="$(find backups -name 'db-*.dump' | sort | tail -n 1)"
  ./restore.sh --check "$newest"
}
run "Making a backup and reading it back" backup_reads_back

# --------------------------------------------------------------------------- #
# 8. The phone app
# --------------------------------------------------------------------------- #

title "8. The phone app"

had_key=true
[ -f app-key/suqe-release.jks ] || had_key=false
attempt "Making it for $domain" ./app.sh --quiet
if $worked; then
  ok "https://$domain/suqe.apk"
else
  warn "Not this time: $(tail -n 1 "$LOG" | cut -c1-300)"
  note "Suqe itself is running. To try this part again:  sudo bash $here/app.sh"
fi

# What an update leaves behind would fill the disk in the end.
{ docker image prune -f && docker builder prune -f --filter until=336h; } >> "$LOG" 2>&1 || true

# --------------------------------------------------------------------------- #
# 9. Your account
# --------------------------------------------------------------------------- #

manage() { docker compose exec "$@" 9>&-; }
has_admin() { manage -T api python -m app.manage list-admins 2>> "$LOG" < /dev/null | grep '@' > /dev/null; }

if ! $keep; then
  title "9. Your account"
  if has_admin; then
    ok "There is an administrator already"
  else
    name="${SUQE_NAME:-}"
    if [ -z "$name" ]; then
      note "You sign in to the console as $email. It is where you approve"
      note "payments, set your prices and help shops."
      ask name "Your name:" "Suqe"
    fi
    note "Now choose a password of at least 12 characters. Nothing shows as you type."
    for try in 1 2 3 4 5; do
      manage api python -m app.manage create-admin --email "$email" --name "$name" < /dev/tty && break
      has_admin && break
      [ "$try" -lt 5 ] || die "No administrator was made." "Suqe is running. Make one later:  sudo bash $here/setup.sh"
      note "Try that again."
    done
    ok "$email can sign in to the console"
  fi
fi

printf '\n%s%sSuqe is running.%s\n\n' "$bold" "$green" "$plain"
note "The website, where shops sign up     https://$domain"
note "Your console                         https://$domain/admin"
note "The guide for shops                  https://$domain/guide?lang=am"
if [ -f app/suqe.apk ]; then
  note "The phone app, for Android           https://$domain/suqe.apk"
  if [ -f app/suqe-owner.apk ]; then
    note "The owner's, for the payment check   https://$domain/suqe-owner.apk"
  fi
  if $tty; then
    printf '\n'
    note "Point a phone's camera at this to get the app:"
    docker run --rm --network none suqe-app-signer qrencode -t ANSIUTF8 -m 2 "https://$domain/suqe.apk" 2>> "$LOG" || true
  fi
fi
if ! $keep; then
  printf '\n'
  note "${bold}Do this now:${plain} keep a copy of the settings somewhere safe, off this server."
  note "Without them the database and its backups cannot be opened. To see them:"
  note "    sudo cat $here/.env"
fi
if [ -f app-key/suqe-release.jks ] && { ! $had_key || ! $keep; }; then
  printf '\n'
  if $keep; then also="Do this now:"; else also="And this:"; fi
  note "${bold}$also${plain} keep a copy of the phone app's key. Without it no phone that has"
  note "the app can ever be updated. On your own computer, paste:"
  note "    scp -r root@$domain:$here/app-key suqe-app-key"
fi
if ! $keep; then
  if is_temporary "$domain"; then
    printf '\n'
    note "Typing $address into a browser leads there too."
    note "This address is for the time being. When you have your own domain, point it"
    note "at $address and run:   sudo bash $here/setup.sh"
  fi
  printf '\n'
  note "To put in a newer Suqe later:   sudo bash $here/update.sh"
fi

# What Suqe can do that nobody has turned on here. Whatever was turned on once
# and then off again is left out: somebody wanted that.
waiting=()
[ -n "$(setting TELEGRAM_BOT_TOKEN)$(setting TELEGRAM_BOT_TOKEN_OFF)" ] ||
  waiting+=("The evening message, on Telegram     sudo bash $here/telegram.sh")
[ -n "$(setting AFROMESSAGE_TOKEN)" ] ||
  waiting+=("Codes by text message (SMS)          sudo bash $here/sms.sh")
if [ ${#waiting[@]} -gt 0 ]; then
  printf '\n'
  note "${bold}Ready, but not turned on yet.${plain} Each is one line, typed once:"
  for one in "${waiting[@]}"; do note "$one"; done
fi
