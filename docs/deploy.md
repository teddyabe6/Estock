# Putting Suqe on a server

This guide takes you from an empty server to Suqe running at your own address
with HTTPS, daily backups and a phone app that talks to it. Everything it
uses is in [`deploy/`](../deploy). Do the steps in order the first time.

The whole setup was run end to end before it was written down: a new shop
signed up, sold, paid for a year with a slip that the console approved, and a
backup was taken and restored.

## What you need

- **A server** (a VPS) with plain **Ubuntu 24.04**, at least 2 CPU cores, 4 GB
  of memory and 40 GB of disk, and a public address. One is enough for
  hundreds of shops. Choose plain Ubuntu, not an image with a control panel
  (cPanel, Plesk): those take the ports Suqe needs.
- **A domain name**, for example `suqe.example.et`. You can start without one
  and add it later.
- **A second place for backups**: another computer, or cloud storage. A backup
  kept only on the same server is lost with it.

If your provider's panel has a firewall for the server, let SSH (22), 80 and
443 in.

## First start

1. If you have a domain, open its DNS settings where you bought it, and add a
   record: type `A`, the name, and the server's address as the value.

2. Log in to the server, with the user name and password your provider gave
   you:

   ```sh
   ssh root@YOUR-SERVER-ADDRESS
   ```

3. Paste this line there, on the server and not on your own computer. Any
   folder will do: Suqe goes into `/opt/suqe`.

   ```sh
   curl -fsSL https://raw.githubusercontent.com/teddyabe6/Estock/HEAD/deploy/setup.sh -o setup.sh && sudo bash setup.sh
   ```

   It asks for your domain, your email address and your name, then works for
   about ten minutes: it installs Docker, closes every port but SSH, 80 and
   443, turns on the system's security updates, makes the settings with
   secrets of its own, gets the HTTPS certificate, builds Suqe and starts it,
   checks that it answers and that a backup can be read back, makes the phone
   app for your shops, and makes you the administrator (it asks for a
   password, twice, of at least 12 characters).

   Without a domain, press Enter: Suqe starts on a name the server already has,
   such as `vmi123456.contaboserver.net`. It leads to the same IP, and has the
   HTTPS that a bare IP would not: browsers and the phone app need it. Typing
   the IP into a browser takes you there too.

   If it stops, it says why and what to do. Then, or if your connection drops,
   log in and paste the same line again: it carries on from where it was.

4. **Keep a copy of the settings** somewhere safe, off the server. Without the
   password in them the database and its backups cannot be opened, and a new
   `SECRET_KEY` signs everybody out:

   ```sh
   sudo cat /opt/suqe/deploy/.env
   ```

Suqe is in `/opt/suqe`; every command below is run in `/opt/suqe/deploy`, with
`sudo` in front unless you are root.

### Giving it its own domain later

Point the domain at the server (step 1), then:

```sh
sudo bash /opt/suqe/deploy/setup.sh
```

Type the domain when it asks. Suqe goes on at the old address until the new
one has its certificate and everything is rebuilt for it. After that browsers
are sent on from the old address, and a phone whose app was built for it keeps
working until you give it the new one.

### Lock the door

The server's password is guessed at from all over the world from its first
hour. The setup shuts out whoever keeps guessing (`fail2ban`: five wrong
passwords, ten minutes outside, and that goes for you too), but a key is far
safer than any password. On your own computer:

```sh
ssh-keygen -t ed25519                    # Enter to every question
ssh-copy-id root@YOUR-SERVER-ADDRESS     # asks for the password one last time
ssh root@YOUR-SERVER-ADDRESS             # must open without a password
```

Only once that last line opens by itself, turn passwords off, on the server:

```sh
printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' | sudo tee /etc/ssh/sshd_config.d/00-keys-only.conf
sudo systemctl reload ssh
```

Keep that window open and log in once more from a second one before you close
it. If you ever lose the key, your provider's panel has a console (VNC) to get
back in.

### By hand

What `setup.sh` does, for a server it does not suit: install
[Docker](https://docs.docker.com/engine/install/) with its Compose plugin, then

```sh
git clone https://github.com/teddyabe6/Estock.git /opt/suqe && cd /opt/suqe/deploy
install -m 600 .env.example .env
nano .env          # DOMAIN, ACME_EMAIL, SECRET_KEY and POSTGRES_PASSWORD
docker compose up -d --build
docker compose ps                        # everything Up; api, db and web healthy
curl https://YOUR-DOMAIN/health          # {"status":"ok","environment":"production"}
docker compose exec api python -m app.manage create-admin --email you@example.et --name "Your Name"
```

Caddy gets the HTTPS certificate by itself as it starts. If it cannot,
`docker compose logs caddy` says why: almost always DNS that does not point at
the server yet, or a closed port 80.

## The console

Sign in at `https://YOUR-DOMAIN/admin`.

The first sign-in sets up a second step. It shows a square: scan it with an
authenticator app on your phone (Google Authenticator, Microsoft
Authenticator, Aegis), type the six-digit code it shows, and the console
opens. From then on every sign-in asks for the app's code after the password.
You are given **eight recovery codes**, once: write them down or keep them
somewhere away from the phone. Each opens the console once if the phone is
lost.

The demo data (`python -m app.seed`) refuses to load on a live server: its
accounts have passwords written in this repository.

## Before the first shop signs up

In the console at `/admin`:

- **Plans.** A new server has none. Add each plan under *Plans → New plan*:
  its name, the price per month, and, if you want, prices for 3 months, 6
  months and a year (leave one empty and the plan is not sold for that long).
  A shop whose trial has ended chooses from these; without any, it has nothing
  to pay for.
- **How shops pay.** Under *Payments → How shops pay*, the bank accounts or
  telebirr numbers shops send money to. Shops see them once they choose a plan.
- **Settings.** The switches: *registration open*, *verify phone at signup*
  (leave off until text messages work, below), *marketplace open*. And the
  oldest phone app version allowed.
- **Support and legal** (also under *Settings*). Who runs Suqe (a person or
  a company: the privacy policy names it as responsible for the data) and how
  shops reach you: a support phone, a Telegram username, an email. Each shows
  on the sign-in and password pages, under More in both apps, and in the
  privacy policy and terms. Until you fill it in, those places name no way to
  reach anybody. The same card has *Say "This is not a tax receipt"*: leave
  it on until an accountant has confirmed what an Ethiopian receipt must
  carry.
- **Payments every day.** A shop that paid is waiting for you to approve its
  slip, and is told it usually takes under a day.

**Three months free.** Every new shop is free for 90 days, from
`DEFAULT_TRIAL_DAYS=90` in `.env`, and the sign-up page on the web and in the
app says "Free for 3 months". In its last week the shop is reminded, and
when it ends the shop can still see everything but not record until it
pays. To end the offer, set a smaller number and run `docker compose up -d`:
only shops that sign up after that get the new length. To give one shop more
time, open it in the console and change its *Trial*.

## Text messages

Two things use them: the code a new shop confirms its phone number with, and
the code that chooses a forgotten password (*Forgot your password?* on the
web and in the app). Until they are set up nothing is sent: new shops are not
asked for a code, and the password pages say to call support, with the number
from the console.

They go through [AfroMessage](https://afromessage.com), which reaches Ethio
Telecom and Safaricom. From your account there you need the **API key** (in
its menu, *API KEYS → Manage API Keys*: the long text under *API KEY*), the
**identifier ID** (under *IDENTIFIERS*) and, once AfroMessage has approved it,
the **sender name**. Whoever has the API key can spend your credit: never show
it in a picture or a message. Then, on the server:

```sh
sudo bash /opt/suqe/deploy/sms.sh
```

It asks for the three, and sends one real message to your own phone and one to
a phone AfroMessage does not know. Only when you say both have arrived does
Suqe start using it: from then on a new shop confirms its number with a code.
If AfroMessage refuses, it says why in AfroMessage's own words.

- **A new account at AfroMessage is in *beta testing*.** It sends only to the
  numbers verified there, under *CONTACTS*, and refuses everybody else's: your
  own phone gets the message and no shop would. Ask AfroMessage what it needs
  to open the account for every number (others report a business licence and a
  contract). Leave text messages off until then, and afterwards run
  `sudo bash /opt/suqe/deploy/sms.sh on`: it keeps what you typed.
- **Keep some credit there.** When it runs out no code can be sent, and no new
  shop can sign up. Until you have topped it up, turn off *verify phone at
  signup* in the console, under *Settings*.
- `sudo bash /opt/suqe/deploy/sms.sh off` stops all messages, and `on` starts
  them again. Run it with neither for a new API key or sender name.
- **A code that is not sent** shows in the console under *Activity*, as *SMS
  not sent*, with AfroMessage's own reason. The person signing up is only told
  to try again later.

## The evening message on Telegram

Every evening Suqe tells each owner on Telegram how the day went: all is good,
or where to look ([evening-message.md](evening-message.md)). It is free, and
needs a bot of your own. On the server:

```sh
sudo bash /opt/suqe/deploy/telegram.sh
```

It tells you how to make the bot with
[@BotFather](https://core.telegram.org/bots/tutorial#obtain-your-bot-token)
(two minutes, on [web.telegram.org](https://web.telegram.org)), asks for the
bot's **key**, asks Telegram whose key it is, starts Suqe again and has you
press *Start* in the bot. When it has answered you, every shop has *More →
Evening message*.

- **The bot's username can never be changed**, and people see it. Its name can:
  in @BotFather, `/mybots`. Not sure of the username yet? Take any for now.
  While only you use the bot, making another later costs nothing.
- **Whoever has the key can write as your bot.** Never show it in a picture or
  a message. If somebody has seen it: `/revoke` in @BotFather, then run
  `telegram.sh` again with the new key. Nobody has to connect again.
- **Another bot is another sender.** Telegram lets a bot write only to those
  who pressed *Start* in that very bot, so with a new one every owner has to
  connect again. The script says so before it changes anything.
- `sudo bash /opt/suqe/deploy/telegram.sh off` stops all of it, and `on`
  starts it again: whoever was connected still is.
- **Is it working?** The console shows it under *Settings*, with how many get
  the message, and Telegram's own words when something is wrong.
- **Telegram does not always open in Ethiopia.** It has been blocked there at
  times. Your server is not in Ethiopia and goes on sending; whoever cannot
  open Telegram reads the same answer in the app, under *More → Evening
  message*.

## Email (optional)

Most shops sign in with a phone number and never need email. For those who
gave one, set `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` and
`SMTP_FROM` in `.env` (any provider's SMTP details) and run
`docker compose up -d`; *Forgot your password?* then also offers a link by
email. Without `SMTP_HOST` nothing is sent and the page offers the phone only,
rather than promise a link that never comes. Ask for a reset link to your own
address once to see it arrive.

## Privacy policy, terms and deleting an account

The web app serves `/privacy`, `/terms` and `/delete-account`, in English and
Amharic, filled in with the name and contact from *Support and legal*. Sign-up
links to the first two; More links to all three in both apps.

**They are a first draft.** They were written from what Suqe really keeps and
does, but a lawyer should read both languages before launch: in particular
the Proclamation's number and the authority to complain to, the limit on
responsibility, and what the law requires you to keep. The text lives in
`web/src/lib/legal.ts`. If you change `BACKUP_KEEP_DAYS`, change
`BACKUP_DAYS` there too: the policy promises how long a backup is kept.

**Deleting an account**, which Google Play requires in the app and on the
web (More → *Delete your account*, or `/delete-account` without the app):

- Somebody who works in a shop is erased at once: their phone number, email
  and password go, and they leave every shop. Their name stays on the sales
  they made, which are the shop's records.
- A shop's only owner schedules the shop to be erased **30 days** later. Its
  online shop closes at once; every screen shows the day; the owner can press
  *Keep the shop* until then. The console's shop list marks it.
- On the day, the worker erases everything the shop kept, its files, and the
  accounts of staff who work nowhere else, then the owner's. The activity log
  keeps a record that it happened, with the subscription invoices the shop
  paid. Running the daily jobs from the console does the same.
- Copies of an erased shop stay in backups until they roll off
  (`BACKUP_KEEP_DAYS`). Restoring a backup brings back whatever it holds:
  after a restore, look in the console's *Activity* for "Erased …" records
  newer than the backup, and erase each of those shops again:

  ```sh
  docker compose exec api python -m app.manage erase-shop --slug THEIR-LINK-NAME --reason "erased again after a restore"
  ```

In the Play Console, give `https://YOUR-DOMAIN/privacy` as the privacy policy
and `https://YOUR-DOMAIN/delete-account` as the account deletion link, and
fill in the Data safety form from the policy: names, phone numbers, emails,
the shop's records and photos the person chooses; nothing sold, nothing for
advertising, everything encrypted on the way.

## The guide for shops

`https://YOUR-DOMAIN/guide` says how to use Suqe, step by step, with
pictures, in Amharic and English. It is open to anybody. The phone app links
to it from the sign-in page, *Getting started* and *More → How to use Suqe*,
at the address in `PUBLIC_BASE_URL`; the web app from *More*, the side menu
and the sign-in page.

To send somebody to it in Amharic, whatever their phone is set to, share
`https://YOUR-DOMAIN/guide?lang=am`, or one topic, such as
`https://YOUR-DOMAIN/guide/sell?lang=am`. For a shop with little internet,
make the PDFs and send those instead
([scripts/guide/README.md](../scripts/guide/README.md)):

```sh
node scripts/guide/pdf.js --site https://YOUR-DOMAIN --out-dir guides
```

It does not name your prices, your accounts or your support number: it says
where the app shows them, and *Support and legal* fills in the contact at the
foot of each page.

## The phone app (Android)

Your server makes the app for its own shops, and keeps it at

```
https://YOUR-DOMAIN/suqe.apk
```

Open that on an Android phone, or send it to a shop on Telegram. The phone
asks to allow installing from there the first time: that is normal for an app
that does not come from the Play Store.

There is a second one beside it, for a shop's owner alone:

```
https://YOUR-DOMAIN/suqe-owner.apk
```

It is the same app, and it can also read the bank's messages for the
[payment check](payment-check.md). Do not send it to everybody: Google's Play
Protect may stop an app from a website that asks to read messages. Owners who
want it find it in the app, under **More → Payment check**, and install it
over the usual one. [payment-check.md](payment-check.md#turning-it-on) says
what to do when a phone refuses.

`setup.sh` and `update.sh` make both by themselves, and `sudo bash
/opt/suqe/deploy/app.sh` does only that. GitHub builds the app whenever it
changes, starts it on an emulator, and leaves it for servers to fetch
(`.github/workflows/app.yml`). What it leaves belongs to nobody: your server
writes its own address in and signs it with its own key, in a few seconds.

### Keep a copy of its key

Android installs an update only over an app signed with the same key. The key
is made the first time, in `/opt/suqe/deploy/app-key`. **If it is lost, no
phone that has the app can ever be updated:** each has to delete it and start
over, and loses any sale it has not sent. Take a copy, on your own computer:

```sh
scp -r root@YOUR-DOMAIN:/opt/suqe/deploy/app-key suqe-app-key
```

Keep it in two safe places. Whoever has it can sign an app that phones take
for yours: never send it to anybody, and never put it in the repository. On a
new server, put the folder back before you run `setup.sh`.

If you made a key before, put it there yourself, as `suqe-release.jks`, with a
`key.properties` beside it that has `storePassword=`, `keyPassword=` and
`keyAlias=suqe`.

### When there is a new version

`update.sh` puts the new app at the same address. Phones that have an older one
say that a new one is ready, with a button that fetches it; people install it
over the old one and nothing on the phone is lost. An owner's phone fetches the
new owner's app. An older app keeps working until you raise the *Minimum
version* in the console, under *Settings*.

A link you set there yourself as *Download link*, to the Play Store for
example, is left alone, and so is one for the owner's app.

### On the Play Store later

Give Google this same key when you set up Play App Signing, rather than let it
make one, or phones that installed the app from your server will not take the
update from the Play Store. The app's id is `et.suqe.app`; it can never change
once people use it.

### Building it yourself

With Flutter and the Android SDK on your computer (`scripts/setup-android.sh`),
put `suqe-release.jks` from the key's folder in `mobile/android/app/` and its
`key.properties` in `mobile/android/` (git ignores both), and:

```sh
make build-apk API_URL=https://YOUR-DOMAIN/api/v1
```

Raise the version in `mobile/pubspec.yaml` and `mobile/lib/core/version.dart`
for every release.

**Phones with a test APK from before** have a different app: another id
(`et.estock.estock_mobile`) and a debug key. The new app installs beside it
rather than over it. On each one: open the old app while online and wait until
it no longer says anything is waiting to be sent, then uninstall it, and
install the new one.

The app has not been built for iPhone yet: that needs a Mac with Xcode and an
Apple Developer account.

## Backups

The `backup` service writes the database and the uploaded files (slips,
logos, product photos) to `deploy/backups/` once a day, keeps 14 days, and
makes them readable by root only. A backup must read back before it counts.
Take one now at any time:

```sh
docker compose exec backup sh /backup.sh
```

**Copy them off the server every day.** For example, from another Linux
machine, with SSH access to the server, a line in that machine's crontab:

```sh
30 3 * * * rsync -a --rsync-path="sudo rsync" you@YOUR-SERVER:/opt/suqe/deploy/backups/ ~/suqe-backups/
```

### Test that a backup restores

Do this the day you go live, and every few months after:

```sh
sudo ./restore.sh --check backups/db-20261215-230000.dump
```

It restores the backup into a scratch database next to the live one, says how
many shops, people, products and sales are in it, and removes the scratch
database. Nothing live changes.

### Restore for real

Only to undo a disaster: everything recorded since the backup is lost.

```sh
sudo ./restore.sh backups/db-20261215-230000.dump backups/uploads-20261215-230000.tar.gz
```

It asks you to type `RESTORE`, stops the API, the worker and the backups,
puts the database and the files back, and starts them again.

## Updating to a new version

```sh
sudo bash /opt/suqe/deploy/update.sh
```

It makes a backup first, fetches the newest code, builds it, starts it and
checks that it answers. The site is away for less than a minute; a phone keeps
any sale made in that time and sends it after. The API applies new database
migrations itself as it starts. The new phone app comes with it, and phones are
told that it is ready; an older one keeps working until you raise the oldest
version allowed.

At its end it names what is there and was never turned on, each with its one
line: the evening message, and codes by text message. What you turned off
yourself it leaves out.

Run it once a month even with no new version: it also puts in the security
fixes of the system images.

## Looking after it

- **Is it up?** Point an uptime monitor (UptimeRobot, Better Stack, or any
  other) at `https://YOUR-DOMAIN/health/ready`: it answers only when the API
  and the database both work.
- **Logs:** `docker compose logs -f api`, and `docker compose logs worker`,
  which writes `daily_jobs_completed` once an hour. Docker keeps about 50 MB of
  log per service.
- **Administrators:**

  ```sh
  docker compose exec api python -m app.manage list-admins
  docker compose exec api python -m app.manage set-admin-password --email you@example.et
  docker compose exec api python -m app.manage disable-admin --email someone@example.et
  docker compose exec api python -m app.manage reset-second-step --email you@example.et
  ```

  A new password ends every session opened with the old one; a disabled
  administrator is out at once. `reset-second-step` is for a lost phone with
  no recovery code left: it ends that administrator's sessions, and their
  next sign-in sets the authenticator app up again. The authenticator's
  secret is sealed with `SECRET_KEY`: a new `SECRET_KEY` means every
  administrator needs `reset-second-step` too.
- **An owner forgot their password:** once text messages work, *Forgot your
  password?* sends them a code themselves. Until then, or if their phone is
  lost: in the console, open the shop and use *Owner forgot their password*.
  It gives a code the owner uses in the app with their phone number. It works
  for one day.
- **Somebody asks you to delete their shop** and cannot do it themselves
  (lost phone, no password): make sure it is really the owner, then
  `docker compose exec api python -m app.manage erase-shop --slug THEIR-LINK-NAME --reason "owner asked by phone"`.
  It erases at once, after you type the link name again, and the activity log
  keeps the reason. A staff member's own account they delete in the app.
- **The API's own documentation** (`/docs`) is off on a live server. Set
  `API_DOCS=true` in `.env` and run `docker compose up -d` to look something
  up, then turn it off again.
- **Behind Cloudflare or another proxy.** The setup expects Caddy to be the
  only proxy, so rate limits count each visitor's own address. With another in
  front, tell Caddy to trust it (`trusted_proxies` in the Caddyfile) and set
  `TRUSTED_PROXY_HOPS=2`; otherwise every visitor shares one sign-in limit.
- **One worker, always.** It is what listens to the Telegram bot, and Telegram
  refuses two that listen to one bot. So do not run a second Suqe with the
  same bot's key either, for example on a test server: make that one a bot of
  its own.
- **One API process, on purpose.** Sign-in and sign-up limits are counted in
  its memory. Running more than one needs those limits moved first.

## Known limits on the day you go live

These are written up in [review-2026-12.md](review-2026-12.md) and
[roadmap.md](roadmap.md). None stops a pilot; know them before you promise
anything:

- **Forgotten passwords** reset themselves by text message only once
  AfroMessage works (above); until then they go through you.
- **The privacy policy and terms** are a draft until a lawyer has read them.
- **A sale kept on a phone for more than a week** with no connection is
  dated when it arrives, and judged by that day's prices.
- **No iPhone app** yet.

## Go-live checklist

- [ ] DNS for the domain points at the server; ports 80 and 443 are open
- [ ] `setup.sh` ran to "Suqe is running"; a copy of `deploy/.env` kept somewhere safe
- [ ] SSH opens with a key, and passwords are turned off
- [ ] `docker compose ps`: everything `Up`, and `api`, `db`, `web` `healthy`
- [ ] `https://YOUR-DOMAIN/health` says `"environment":"production"`
- [ ] Your platform administrator made with `python -m app.manage`, signed in at `/admin`, the authenticator app set up and the eight recovery codes kept away from the phone
- [ ] Plans added, with their prices; how shops pay filled in
- [ ] `DEFAULT_TRIAL_DAYS` is the free time you mean to give (90 = three months)
- [ ] A test shop signed up, sold something, sent a slip, and you approved it (keep it as yours, or suspend it in the console)
- [ ] `https://YOUR-DOMAIN/suqe.apk` installed on a phone, and signed in; a copy of `deploy/app-key` kept off the server
- [ ] Test phones: waiting sales sent, old app uninstalled, the new one installed
- [ ] The payment check, before you offer it: `https://YOUR-DOMAIN/suqe-owner.apk` on the phone that gets your own bank's messages, turned on, and a real transfer of a few birr seen at a till
- [ ] `docker compose exec backup sh /backup.sh`, then `sudo ./restore.sh --check` on that backup
- [ ] Backups copied to another machine every day
- [ ] An uptime monitor on `/health/ready`
- [ ] Text messages: `sms.sh` run to "Text messages are on", and a real sign-up code received; or left off on purpose
- [ ] The evening message: `telegram.sh` run to "The evening message is ready", and your own shop's message read on your phone; or left off on purpose
- [ ] *Support and legal* filled in: who runs Suqe, a support phone at least; seen on the sign-in page
- [ ] On a test phone, *More → How to use Suqe* opens the guide, in Amharic
- [ ] The privacy policy and terms read by a lawyer, in English and Amharic
- [ ] Play Console: privacy policy `https://YOUR-DOMAIN/privacy`, account deletion `https://YOUR-DOMAIN/delete-account`, Data safety form filled in
- [ ] *This is not a tax receipt* left on until an accountant says otherwise
- [ ] Email: SMTP set up and a reset link received, or left unset on purpose
