# Putting Suqe on a server

This guide takes you from an empty server to Suqe running at your own address
with HTTPS, daily backups and a phone app that talks to it. Everything it
uses is in [`deploy/`](../deploy). Do the steps in order the first time.

The whole setup was run end to end before it was written down: a new shop
signed up, sold, paid for a year with a slip that the console approved, and a
backup was taken and restored.

## What you need

- **A server** running Ubuntu 24.04 (or any Linux that runs Docker), with at
  least 2 CPU cores, 4 GB of memory and 40 GB of disk. One server is enough for
  hundreds of shops.
- **Docker Engine with the Compose plugin.** Install it as
  [docs.docker.com/engine/install/ubuntu](https://docs.docker.com/engine/install/ubuntu/)
  describes.
- **A domain name**, for example `suqe.example.et`, whose DNS `A` record points
  at the server's public IP address.
- **Ports 80 and 443 open** to the internet. Nothing else needs to be open
  except SSH for you.
- **A second place for backups**: another computer, or cloud storage. A backup
  kept only on the same server is lost with it.

## First start

1. Copy the repository to the server and go into `deploy/`:

   ```sh
   git clone https://github.com/teddyabe6/Estock.git suqe
   cd suqe/deploy
   ```

2. Make the settings file and fill it in:

   ```sh
   cp .env.example .env
   chmod 600 .env
   python3 -c "import secrets; print(secrets.token_urlsafe(48))"   # for SECRET_KEY
   python3 -c "import secrets; print(secrets.token_urlsafe(24))"   # for POSTGRES_PASSWORD
   nano .env
   ```

   Set `DOMAIN` (without `https://`), `ACME_EMAIL`, `SECRET_KEY` and
   `POSTGRES_PASSWORD`. Keep a copy of `.env` somewhere safe: without
   `POSTGRES_PASSWORD` you cannot open the database, and a new `SECRET_KEY`
   signs everybody out.

3. Start it. The first build takes several minutes.

   ```sh
   docker compose up -d --build
   ```

4. Check it. Every service should say `Up`, and `api`, `db` and `web` say
   `healthy` within a minute:

   ```sh
   docker compose ps
   curl https://YOUR-DOMAIN/health        # {"status":"ok","environment":"production"}
   ```

   Caddy gets the HTTPS certificate by itself the first time someone opens the
   site. If it cannot, `docker compose logs caddy` says why — almost always DNS
   that does not point at the server yet, or a closed port 80.

5. Make yourself the platform administrator. A live server has no demo data,
   so this is the only way in to the console:

   ```sh
   docker compose exec api python -m app.manage create-admin --email you@example.et --name "Your Name"
   ```

   It asks for a password twice: at least 12 characters. Then sign in at
   `https://YOUR-DOMAIN/admin`.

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

With `SMS_PROVIDER=log` (the default) nothing is sent: codes are written to
the API's log, and checking a new shop's phone number at sign-up stays off.

To send real messages through AfroMessage, put its token, identifier id and
sender name in `.env`, set `SMS_PROVIDER=afromessage`, and run
`docker compose up -d`. **No real message has been sent from Suqe yet.** Sign
up a test shop with your own number and wait for the code before you turn on
*verify phone at signup* in the console. If it does not arrive,
`docker compose logs api` shows what AfroMessage answered.

## The phone app (Android)

### Once: make the release key

Every copy of the app you hand out must be signed with the same key. Android
installs an update only over an app signed with the key it was first signed
with; a phone that has to delete the app to change key loses any sales it has
not sent. Make the key once, on your own computer, and keep it safe:

```sh
keytool -genkey -v -keystore ~/suqe-release.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias suqe
```

Keep the `.jks` file and its passwords in two safe places (a password manager
and an offline copy). If they are lost, no update can ever be installed over
the app again. Never put them in the repository; `*.jks` and `key.properties`
are ignored by git.

Then make `mobile/android/key.properties`:

```properties
storePassword=the password you chose
keyPassword=the password you chose
keyAlias=suqe
storeFile=/home/you/suqe-release.jks
```

### Each release: build the APK

```sh
make build-apk API_URL=https://YOUR-DOMAIN/api/v1
```

It refuses to run without `key.properties` or without an `https://` address.
The APK is `mobile/build/app/outputs/flutter-apk/app-release.apk`. Check it
carries your key, not a debug one:

```sh
keytool -printcert -jarfile mobile/build/app/outputs/flutter-apk/app-release.apk
```

The owner should be the name you gave `keytool`, not "Android Debug".

Raise the version in `mobile/pubspec.yaml` for every release, and set the
oldest version allowed in the console's *Settings*.

The app's id on Android is `et.suqe.app`; it can never change once people
use it.

**Phones with a test APK from before** have a different app: another id
(`et.estock.estock_mobile`) and a debug key. The release app installs beside
it rather than over it. On each one: open the old app while online and wait
until it no longer says anything is waiting to be sent, then uninstall it, and
install the release APK.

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
30 3 * * * rsync -a --rsync-path="sudo rsync" you@YOUR-SERVER:suqe/deploy/backups/ ~/suqe-backups/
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
cd suqe/deploy
docker compose exec backup sh /backup.sh     # a backup first
git pull
docker compose up -d --build
```

The API applies new database migrations itself as it starts. The server goes
first; the web app is rebuilt in the same step, and phones update when you
hand out the new APK. An older phone keeps working until you raise the
oldest version allowed.

Once a month, even with no new version, rebuild to pick up security fixes in
the system images:

```sh
docker compose build --pull && docker compose up -d
```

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
  ```

  A new password ends every session opened with the old one; a disabled
  administrator is out at once.
- **An owner forgot their password:** in the console, open the shop and use
  *Owner forgot their password*. It gives a code the owner uses in the app with
  their phone number. It works for one day.
- **The API's own documentation** (`/docs`) is off on a live server. Set
  `API_DOCS=true` in `.env` and run `docker compose up -d` to look something
  up, then turn it off again.
- **Behind Cloudflare or another proxy.** The setup expects Caddy to be the
  only proxy, so rate limits count each visitor's own address. With another in
  front, tell Caddy to trust it (`trusted_proxies` in the Caddyfile) and set
  `TRUSTED_PROXY_HOPS=2`; otherwise every visitor shares one sign-in limit.
- **One API process, on purpose.** Sign-in and sign-up limits are counted in
  its memory. Running more than one needs those limits moved first.

## Known limits on the day you go live

These are written up in [review-2026-12.md](review-2026-12.md) and
[roadmap.md](roadmap.md). None stops a pilot; know them before you promise
anything:

- **Forgotten passwords** go through you (above). No email or text message
  resets them yet.
- **The console has one password and no second step.** Use a long password,
  keep few administrators, and disable anyone who leaves.
- **A sale made offline is priced and dated when the phone syncs**, not when
  it was made. If a price changes in between, the sale can stop with "needs
  your attention". Left as it is at your request.
- **On a shared phone**, sales waiting to send go out under whoever signs in
  next.
- **Text messages** have not been tried with a real AfroMessage account.
- **No iPhone app** yet.

## Go-live checklist

- [ ] DNS for the domain points at the server; ports 80 and 443 are open
- [ ] `deploy/.env` filled in, `chmod 600`, and a copy kept somewhere safe
- [ ] `docker compose ps`: everything `Up`, and `api`, `db`, `web` `healthy`
- [ ] `https://YOUR-DOMAIN/health` says `"environment":"production"`
- [ ] Your platform administrator made with `python -m app.manage`, and signed in at `/admin`
- [ ] Plans added, with their prices; how shops pay filled in
- [ ] `DEFAULT_TRIAL_DAYS` is the free time you mean to give (90 = three months)
- [ ] A test shop signed up, sold something, sent a slip, and you approved it (keep it as yours, or suspend it in the console)
- [ ] Release key made and kept in two places; `make build-apk` with your `https://` address; the APK's certificate checked
- [ ] Test phones: waiting sales sent, old app uninstalled, release APK installed
- [ ] `docker compose exec backup sh /backup.sh`, then `sudo ./restore.sh --check` on that backup
- [ ] Backups copied to another machine every day
- [ ] An uptime monitor on `/health/ready`
- [ ] Text messages: left on `log`, or one real code received before turning on *verify phone at signup*
