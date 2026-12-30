# Suqe (ሱቄ)

Shop management, inventory, sales, credit and an online catalogue for Ethiopian
small and medium businesses.

One catalogue and one stock ledger serve both the counter and the online shop.
A business owns its branches, staff, catalogue and transactions, and no
business can see another's data.

## What works today

| Area | Status |
| --- | --- |
| Registration, business profile, first branch, staff invitations | Done — the inviter gets the accept link to pass on; an existing account keeps its password and types it to accept |
| Roles and granular permissions, branch assignment, tenant isolation | Done |
| Products, categories, variants, cost and price fields, opening stock | Done, with editing and a price suggestion from the pricing rule |
| Spreadsheet import: upload → map → preview → confirm | Done, in the API and the web app |
| Stock ledger, receiving, transfers, adjustments, counts, low-stock alerts | Done; a transfer received short posts the shortfall as a loss |
| Purchases: goods bought, each with its number; saving one adds the stock | Done; a Purchases list on the web and the phone finds one by its number, the supplier or their invoice |
| Price warning: goods bought dearer that now sell too cheaply | Done on the web and the phone; said as soon as the purchase is saved, on Home and in the evening message, with a better price in one tap; a whole kind can be raised at once and put back ([docs/price-warning.md](docs/price-warning.md)) |
| Expenses: rent, wages, transport and the rest, by whoever paid | Done; the owner sees where the money went by what, who and branch, and the sales report shows profit after expenses |
| Point of sale: search, barcode, discounts, split payment, credit, receipts | Done; part cash, part Telebirr on both tills, change from the cash |
| Payment check: did the telebirr or bank transfer come in? | Done on the web and the phone; the owner's Android phone passes on what the bank's message says, the till waits for it, and the evening lists money without a sale and sales without money; with no such phone, the payment number is asked for and never taken twice ([docs/payment-check.md](docs/payment-check.md)) |
| Related products: what goes with an item | Done; under each product in the online shop, and at the till when the owner turns it on — the owner's own picks first, then what sells with it, then its group |
| End of the day: the money by each way of paying, and the drawer counted | Done on the web and the phone; the count and the difference are kept per branch and day |
| Evening message: how the day went, in one answer | Done on the web and the phone, and sent to the owner on Telegram each evening: all is good, or where to look, from the drawers, the transfers, the five items counted on the shelf, cancelled sales and goods taken off by hand; it never names a customer or a worker ([docs/evening-message.md](docs/evening-message.md)) |
| Five items a day: the app picks them, somebody counts, and what is missing is known the same evening | Done on the web and the phone; counted without seeing the books' number, and the owner reads it in the evening message ([docs/five-items.md](docs/five-items.md)) |
| Returns and refunds | Done, on the sale's own page on the web and the phone — part returns, damaged goods written off, value against an outstanding balance before any cash |
| Customers and suppliers with transaction history | Done |
| Credit receivables and payables, partial payments, due dates, reminders, follow-up | Done |
| ዱቤ page: each customer sees what they took, paid and still owe | Done on the web and the phone; the shop sends the link with a polite reminder from its own phone, by SMS or Telegram; debts from the paper notebook can be written in; one payment covers several debts, and money that comes in by telebirr or the bank closes the debt of whoever sent it ([docs/debt-page.md](docs/debt-page.md)) |
| Online shop: catalogue by category, product pages with photos, basket, proforma requests, secure share links | Done; a request arrives priced from the catalogue for the seller to confirm, and the customer's link tracks it through to the sale |
| Central marketplace: every listed shop's products in one catalogue, searchable across vendors | Done; a new shop starts open online and on the marketplace, and a new product starts in its online shop, each switchable off; a suspended or lapsed shop never appears |
| One basket spanning shops, and one request each shop answers separately | Done; each vendor sees only its own part, the buyer tracks them all on one link and accepts them one by one |
| Dashboards and reports for sales, profit, stock, branches and credit | Done, with CSV export |
| Trial and subscription state, platform-admin surface, audit trail | Done; support access is read-only and audited, and the console asks for an authenticator app's code after the password |
| Plan limits on branches, staff and products | Done; a downgrade never takes data away, only the next addition is refused |
| Sign-in rate limiting, password reset | Done; a forgotten password is reset with a code by SMS, or by an email link where SMTP is set |
| Support contact, privacy policy, terms, account deletion | Done; the contact is set in the console and shown in both apps; deleting an account works in the app and on the web, and a shop's only owner gets 30 days to change their mind |
| A guide for the people in the shop: how to use it, step by step, with pictures | Done; at `/guide` in Amharic and English, opened from both apps, and checked against the app in CI ([scripts/guide](scripts/guide/README.md)) |
| Amharic and English interface, ETB, Ethiopian phone formats, business-local dates | Done; both apps and the server's messages, with a language switch; days follow the business's timezone |
| Flutter mobile app — sales (cash or credit), stock, credit, shop | Done |
| Offline sale capture and sync, with a stated conflict policy | Done (mobile); a queued sale keeps who made it on a shared phone, and is priced and dated when made |
| Product photos from the phone camera | Done; they show in the online shop |
| Payment gateways, AI assistant, purchase orders | Later releases, by design |

## Quick start

To try it by hand, with nothing to install but Python 3.11+ and Node 20+:

```bash
./scripts/demo.sh
```

That installs what it needs, loads a demo business and starts the API and the
web app. It uses SQLite, so there is no database to set up.
[docs/local-setup.md](docs/local-setup.md) covers what to click through, the
mobile app, and what to do when something does not start.

For the fuller setup — PostgreSQL, the background worker, hot reload:

```bash
make docker      # everything in Docker, with demo data
# or
make setup && make migrate seed && make api
```

Once it is up:

- Web app: http://localhost:3000
- API docs: http://localhost:8000/docs
- Health: http://localhost:8000/health

`make help` lists every target. In **Claude Code on the web** none of this is
needed: a SessionStart hook does the setup for you — see
[Working in Claude Code on the web](#working-in-claude-code-on-the-web).

`make docker` seeds the demo business for you; plain `docker compose up`
starts empty.

That creates **Merkato Wholesale** with two branches, four staff accounts, ten
products, stock, sales, a supplier payable, an overdue receivable, a published
storefront and a proforma.

| Account | Email | Password |
| --- | --- | --- |
| Owner | `owner@merkato-demo.et` | `demo-password-123` |
| Manager | `manager@merkato-demo.et` | `demo-password-123` |
| Salesperson | `cashier@merkato-demo.et` | `demo-password-123` |
| Stock user | `store@merkato-demo.et` | `demo-password-123` |
| Platform operator | `admin@suqe.et` | `admin-password-123` |

Sign in as the salesperson to see permissions at work: no cost, no profit, no
business-wide reports, no Shop or Reports tab.

The platform operator signs in at `/admin`, which is a separate console with a
separate account: shops and their access, subscriptions and what each has paid,
plans, the switches that open or close registration and the marketplace, and
everything recorded across every shop. It can be open at the same time as a
shop session without disturbing it.

The demo catalogue includes Amharic product names, so you can see Ethiopic text
rendering in both clients.

## Working in Claude Code on the web

`.claude/hooks/session-start.sh` runs on every session start and leaves the
container ready to work: Python and npm dependencies, the Flutter SDK, a running
PostgreSQL with migrations applied and demo data loaded, and `backend/.env` with
a generated secret. It is idempotent, so a cached container finishes in a few
seconds and only a cold one pays for the Flutter download.

It also exports `DATABASE_URL`, `TEST_DATABASE_URL` and `PATH` for the session,
so `make test-backend-pg` and `flutter test` work immediately with no setup.

The hook does nothing on a local machine — `make setup` covers that. To check it
by hand:

```bash
CLAUDE_CODE_REMOTE=true ./.claude/hooks/session-start.sh
```

## Common tasks

| Command | What it does |
| --- | --- |
| `make setup` | Install everything on your own machine |
| `make api` / `make web` / `make mobile` | Run each part |
| `make worker` | Run reminders, low-stock alerts and trial expiry once |
| `make migrate` / `make seed` / `make reset-db` | Database |
| `make test` | Backend (SQLite) and mobile suites |
| `make test-backend-pg` | Backend against PostgreSQL, covering row locking |
| `make lint` | ruff, tsc + eslint, and flutter analyze |
| `make build-web` / `make build-apk` | Production builds (`build-apk` needs the release key) |

## Putting it on a server

On a new server with plain Ubuntu 24.04, log in and paste:

```bash
curl -fsSL https://raw.githubusercontent.com/teddyabe6/Estock/HEAD/deploy/setup.sh -o setup.sh && sudo bash setup.sh
```

It asks for your domain (or starts on a temporary address), then installs,
builds, starts and checks everything: Docker Compose with Caddy for HTTPS,
daily backups with a tested restore, the Android app for this server's shops
at `/suqe.apk`, and the first platform administrator. `deploy/update.sh` puts
in a newer version, `deploy/sms.sh` sets up text messages and
`deploy/telegram.sh` the evening message on Telegram.
[docs/deploy.md](docs/deploy.md) explains it all, and the console. The files
are in [`deploy/`](deploy).

## Tests

```bash
make test              # 487 backend tests on SQLite + 35 mobile tests
make test-backend-pg   # the same backend suite against PostgreSQL, plus a real concurrency test
```

SQLite keeps the loop short. PostgreSQL is not optional, though: it enforces
`VARCHAR` limits and has real row locking, and running the suite against it
caught a bug SQLite accepted silently — see
[docs/architecture.md](docs/architecture.md). One test only runs there: two
transactions asking for a sale number at the same moment, proving the second
waits for the first.

The suite covers what the PRD asks for: pricing and landed cost, credit
balances and due-date rules, permission boundaries, proof that one business
cannot read or modify another's data, duplicate submissions and retries,
timezone and Amharic handling, rate limiting, account recovery, and the
end-to-end onboarding, import, sale, credit-payment, reminder and proforma
workflows.

CI runs lint, applies migrations, checks the migrations still match the models,
runs the tests against both databases, typechecks and builds the web app, and
analyzes, tests and builds the mobile app.

## Repository layout

```
backend/            FastAPI service — the only place business rules live
  app/core/         Config, database, security, permissions, tenancy, audit,
                    business-local clock, rate limiting
  app/models/       SQLAlchemy models (49 tables)
  app/services/     Domain logic: pricing, inventory, sales, credit, …
  app/api/v1/       HTTP routes and response shaping
  app/workers/      Scheduled reminders, alerts and trial expiry
  alembic/          Migrations
  tests/            487 tests
web/                Next.js app: home, sales and receipts, products and import,
                    stock (receive, adjust, transfer, ledger), online shop
                    (storefront, enquiries, proformas), the central marketplace
                    (browse every shop, cross-shop basket, request tracking),
                    the platform console at /admin (shops, billing, plans,
                    switches, cross-shop activity — a separate sign-in),
                    reports, credit, contacts, notifications, settings,
                    share links
mobile/             Flutter app for the shop floor, works offline
  lib/core/offline/ Outbox, sync service and catalogue cache
  test/             35 tests
docs/               Architecture, decisions and roadmap
scripts/            The demo, phone helpers, and videos/: records the Amharic
                    how-to-use and promotional videos from the real app
```
