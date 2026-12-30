# Roadmap

What is built, what is next, and what is deliberately left for later. Release
scope is controlled: a feature listed for a later release should not arrive in
MVP merely because it is convenient to add.

## Built (MVP)

Everything in PRD section 3.1 except the items listed under *Next* below.
The MVP acceptance gate in PRD section 24 is covered by automated tests in
`backend/tests/test_workflows.py`:

| Acceptance criterion | Test |
| --- | --- |
| A new owner can register, create a business and branch, add products and sell | `test_registration_creates_a_ready_to_use_business`, `test_a_product_needs_only_a_name` |
| A tenant can add branches and users while staying isolated | `test_tenant_isolation.py` (17 tests) |
| Stock stays consistent across sales, receipts, transfers, returns, adjustments | `test_inventory.py`, `test_cached_balances_reconcile_with_the_ledger` |
| Credit sales and purchases with partial payments and accurate due states | `test_credit.py` (36 tests) |
| Reminders and dashboards work without messaging customers | `test_reminder_delivery_notifies_authorised_staff_only` |
| Publish online and receive an enquiry from the same catalogue | `test_the_storefront_uses_the_same_catalogue_and_stock`, `test_an_enquiry_reserves_no_stock` |
| Share a proforma without posting a sale or reducing stock | `test_a_proforma_is_not_a_sale_until_it_is_converted` |
| A customer fills a basket, requests a proforma, and the seller confirms it | `test_storefront.py` (22 tests: pricing from the catalogue, customer matching, review, sending, cancelling, photos) |
| Reports agree with transactions and respect permissions | `test_permissions.py`, `test_profit_figures_are_withheld_without_cost_view`, and a sweep of every cost-bearing route for a caller without `cost:view` |
| Trial expiry applies the policy without deleting data | `test_an_expired_trial_restricts_access_without_deleting_data` |
| Security: rate limiting, account recovery, read-only support access | `test_repeated_failed_sign_ins_are_rate_limited`, `test_password_reset_round_trip`, `test_support_access_can_look_but_not_touch` |
| Concurrent sales, duplicate submissions and retries | `test_concurrency.py`, including a PostgreSQL-only test of two transactions numbering at once |
| A transfer received short keeps every unit accounted for | `test_a_transfer_shortfall_is_posted_as_a_loss_movement` |
| A partial return puts stock and money back without rewriting the sale | `test_returns.py` (32 tests: part returns, rounding across several returns, damaged goods written off, cash against credit, reports net of returns) |
| Plan limits hold without taking data away on a downgrade | `test_plan_limits.py` (15 tests, including a spreadsheet import refused whole) |
| Products from every shop appear in one catalogue without crossing tenant isolation anywhere else | `test_marketplace.py` (30 tests: opt-in at both levels, suspended and lapsed shops excluded, the projection refusing cost and quantity) |
| One basket spanning shops becomes one request each shop answers alone | `test_marketplace.py` — fan-out, per-shop isolation, tracking, withdrawal |
| The platform can tell who has paid, who owes and what is overdue | `test_billing.py` (65 tests: derived balances, reversal and void, idempotent payment, the billing run, the platform's own totals) |
| Paying restores service; a lapsed period withdraws it without deleting anything | `test_billing.py` — renewal, a suspension that paying cannot lift, lapse with every figure still readable |
| The platform owner controls who may register and whether the marketplace takes requests | `test_platform_settings.py` (20 tests: defaults, per-shop override, an unknown key refused, closing registration without touching existing shops) |
| A buyer pays by transfer and sends proof, and the seller confirms it | `test_payment_slips.py` (22 tests: a claim that posts nothing, only after the seller has priced it, a private file, and the seller's judgement recorded) |
| A shopper narrows a catalogue by category and price | `test_storefront.py` — price bounds, sorting, and a refused sort order |
| One shop can be paused on the marketplace without touching its own listing choice | `test_platform_settings.py` — its products leave the catalogue, a stale basket cannot reach it, other shops are unaffected, and its own opt-in is still there when the pause lifts |

The web app now covers every MVP workflow end to end: onboarding, import,
products, sales and receipts, receiving with supplier credit, adjustments and
transfers, the online shop with enquiries and proformas, credit with payments
and follow-up, reports with CSV export, contacts, notifications and settings.
The mobile app covers sales (cash or credit, with a customer picker that works
offline), stock lookup, credit and the shop.

## Also built (ahead of the PRD's own schedule)

Two items the PRD lists for later were built because a shop floor needs them,
and three it does not list:

- **The Flutter app** (PRD section 18 lists it in the architecture): sign-in,
  home, point of sale, stock, online shop, credit and a pending-sync screen.
- **Offline sale capture and sync** (PRD V2): a durable outbox, replay on
  reconnect, and a stated conflict policy. See
  [mobile/README.md](../mobile/README.md). A queued sale keeps who made it
  on a shared phone and never goes to another shop; it is dated when it was
  made and judged by the shop's prices of that time, which the server keeps
  as they change.
- **Related products** (not in the PRD): under each product in the online
  shop, and at the till when the owner turns it on — the owner's own picks
  first, then what sells with it, then its group. See
  [decisions.md](decisions.md#what-goes-with-what).
- **The payment check** (not in the PRD): whether a telebirr or bank transfer
  really came in, out of the bank's message on the owner's phone — at the
  till, aloud, and in the evening beside the day's sales. See
  [payment-check.md](payment-check.md).
- **The customer's debt page** (the PRD lists reminders to customers as a later
  release): each customer on ዱቤ has a page of what they took, paid and still
  owe, a polite reminder goes from the shop's own phone, debts from the paper
  notebook can be written in, and money that comes in by telebirr or the bank
  closes the debt of whoever sent it. See [debt-page.md](debt-page.md).
- **The evening message** (not in the PRD): how the day went, in one answer
  that says all is good or where to look, in both apps and to the owner on
  Telegram each evening. See [evening-message.md](evening-message.md).
- **Five items a day** (not in the PRD): the app picks five goods, somebody
  counts them in two minutes, and what is missing is known the same evening.
  See [five-items.md](five-items.md).
- **The price warning** (not in the PRD): bought at a dearer price, the goods
  that now sell too cheaply are shown at once, each with a better price in one
  tap; a whole kind can be raised together, and put back. See
  [price-warning.md](price-warning.md).
- **The guide** (not in the PRD): how to use Suqe, step by step, with
  pictures of the real app, at `/guide` in Amharic and English and one tap
  away in both apps. See [decisions.md](decisions.md#the-guide).

Offline sync was scoped deliberately narrowly. What is built is offline
**capture of sales**, because that is the operation a shop cannot postpone.
Offline receiving, transfers and stock counts are not built: those are usually
done at a desk, and each needs its own conflict answer.

## Next — completing MVP

Ordered by what a first real shop would miss soonest.

1. **Amharic translations.** Done: the web, the phone app and the server's
   own messages are translated, each with a language switch, and a check on
   each fails on a sentence left in English (`npm run check:amharic`, the
   phone's and the server's wording tests). The operator console stays in
   English on purpose.
2. **Email delivery.** Done for whoever sets `SMTP_HOST`: reset links and
   email reminders go out through any SMTP provider. Without it nothing is
   sent and the password pages offer the SMS code instead. Invitations are
   still passed on by hand: the Team page shows each link with a copy button.
3. **Receipt and proforma PDFs.** Both pages print cleanly today; a server-side
   renderer would make sharing more reliable on low-end phones.
4. **Barcode scanning with the camera.** The sale screens already accept
   scanner input (a scanner types and presses Enter); using the phone camera
   needs a plugin and a permissions flow.
5. **Stock counts in the web app.** The API has the count workflow (start,
   record lines, review variances, post); the web app does not yet have a
   screen for it.

## V1.5

Advanced supplier management, purchase orders, customer-specific and
wholesale pricing, discount approval workflows, advanced stock counting
(blind counts, partial counts by category), richer storefront configuration,
and report exports.

Since: expenses are built (December 2026) — written down by whoever paid,
with the owner's totals by what the money went on and profit after expenses
in the sales report. See "Purchases and expenses" in
[decisions.md](decisions.md). Purchase orders sent ahead of a delivery are
still to come; a purchase is recorded when the goods arrive.

## V2

Richer barcode workflows, delivery integrations, customer loyalty, payment
gateway integration, digital receipts, and additional messaging channels.
Reminders to customers are built, sent by a person from the shop's own phone;
ones that go by themselves are not.

Offline capture of **sales** is done. What remains of offline-first:

- Offline receiving, transfers and stock counts, each needing its own conflict
  answer.
- Offline credit: deliberately excluded for now, because showing a stale
  balance while deciding whether to extend more credit is worse than showing
  nothing.
- A background sync worker that drains the outbox while the app is closed.

## V3

AI business assistant, reorder suggestions, demand forecasting, automated
customer communications, marketplace and discovery, accounting integrations.

## Known gaps worth naming

- **A phone keeps only the first 200 goods and 200 customers, by name.** The
  till, the proforma, buying and the stock screens on the phone find only those,
  whether by name or by barcode. A shop with more cannot sell the rest from it.
  The website asks the server and finds them all. The server can already hand
  the lists out page by page: the phone has to ask for every page and keep them
  (`AppState.refresh`, `CatalogueCache`).
- **Support access hands back a token rather than opening the shop.** The
  console grants it and confirms it is recorded, but the operator has to use
  the token themselves. Opening the shop in a new tab as that session is the
  obvious next step.
- **Returns are on the sale's own page**, on the web ("Take goods back") and
  on the phone. There is no list of all returns across sales yet; a return is
  found through its sale.
- **Purchase returns** are not modelled. Goods going back to a supplier is the
  mirror of a sale return and `PURCHASE_RETURN` exists as a movement reason,
  but nothing creates one.
- **Reminder scheduling** runs hourly from a single worker. That is right for
  the current scale and will need a proper queue before it is not.
- **Query counts** are pinned for the operations that post one stock movement
  per line, for the sales list, and for the customer, supplier, product and
  online-shop lists and the debt-age report (`test_query_counts.py`). The
  other list and report endpoints have no such guard, so an N+1 there would
  not be caught by the suite. `docs/review-2026-12.md` lists the ones measured
  and left as they are.
- **The test suite is not safe to run twice at once** against one PostgreSQL
  database: the session fixture drops and recreates the schema, so two
  concurrent runs destroy each other. Use separate databases, or the SQLite
  path, when running in parallel.
- **Rate limiting** is per process. Sign-in, password reset and storefront
  submissions are limited in memory, which is right for one container; a
  multi-worker deployment needs the same limits at the reverse proxy or a
  shared window behind the same interface.
- **Web tests** are a browser smoke run by hand against the demo data (sign in,
  sell, receipt, credit follow-up, receive stock, edit and import products,
  every page as owner and cashier, phone width). It is not yet automated in CI.
- **The mobile app has no automated end-to-end test.** The offline round-trip
  was verified by hand against a live API (capture offline, reconnect, confirm
  the sale posted). The outbox and sync logic have unit tests; the UI path does
  not have an integration test yet.
- **Backups** are made every day by the production stack in `deploy/`
  (database and uploaded files, kept 14 days, readable by root only), and
  `deploy/restore.sh --check` proves one restores without touching the live
  data; both were run end to end. Copying them off the server is still the
  operator's to set up ([deploy.md](deploy.md)).
- **A sale kept on a phone more than a week** is dated when it arrives, and
  judged by that day's prices: a phone's clock is believed a week back at
  most. Prices from before the price history began (December 2026) have no
  history either.
- **Platform admins have no roles.** Signing in asks for an authenticator
  app's code after the password, but any admin can open a shop or issue an
  owner a reset code; no second admin approves it and the owner is not told.
- **The phone app has never been built for iPhone.** The project is in
  `mobile/ios` (with the photo permission text), but a build needs a Mac
  with Xcode and an Apple Developer account. The "please update" screen
  has one download link, the Android APK, and Android's wording.
- **The Android app comes from the server, not yet from the Play Store.**
  GitHub builds it and starts it on an emulator at every change; each server
  signs it with a key of its own and serves it at `/suqe.apk`
  ([deploy.md](deploy.md)). Losing that key means no phone can be updated,
  and only a copy kept off the server guards against it. The app's id is
  `et.suqe.app`; phones that installed an earlier test build
  (`et.estock.estock_mobile`, debug-signed) must send its waiting sales,
  uninstall it and install the new one once. The Play Store asks for newer
  Android build tools than Flutter 3.27 brings: check that before listing it.
- **The payment check has not met real messages yet.** It reads the banks'
  wording as other people's projects show it, with names and numbers made up,
  and it runs on emulators with messages through the phone's modem. Before
  offering it, turn it on with your own bank's phone and send a few birr. The
  owner's page counts how many of their messages it can read, and says which
  banks we have not seen. M-Pesa is not among them.
- **The owner's app is hard to install from a website.** Google asks owners of
  newer phones to allow it by hand, and may stop it altogether. A USB cable
  goes round the second. The Play Store would go round both, once Google has
  agreed that the app may read messages.
- **The payment check's voice is a computer's**, made with a free program
  (`scripts/voice`). 25 recorded words would replace it in Amharic.
- **The shop's activity log has no screen.** Prices below the shop's own,
  limit changes and the rest are recorded and the API lists them
  (`GET /audit-events`), and the platform console shows them, but neither
  app shows a shop its own log yet.
- **A link's preview does not show the shop's logo.** Proformas, receipts,
  the online shop and the marketplace carry it, but the preview Telegram
  draws for a shared link needs the page's metadata built on the server.
- **Text messages wait for AfroMessage to open the account.** The first real
  one arrived on 23 December 2026, through `api/send` with a bearer token,
  `to`, `message` and `from` (the identifier id); no approved sender name has
  been tried. A new account there is in beta testing and refuses every number
  not verified in it, so no shop would get its code. A code AfroMessage
  refuses is in the console's Activity with the reason, but nothing alerts the
  operator, and when the credit runs out no new shop can sign up.
- **A shop does not see how many buyers looked at its number.** The basket's
  "View contact" is not counted.
- **A product's own discount limit** can only be set through the API. The
  shop-wide limit is in Settings and on the phone, which covers what a small
  shop needs; a per-product field belongs in the product form's rarely used
  options.
