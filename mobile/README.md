# Suqe (ሱቄ) mobile

The Flutter client for shop floor work: record a sale, look up stock, check who
owes what — with or without a connection.

## Running it

```bash
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1   # Android emulator
flutter run --dart-define=API_BASE_URL=http://localhost:8000/api/v1  # iOS simulator
```

On a phone plugged into your computer, with hot reload: set up once with
`../scripts/setup-android.sh`, then run `../scripts/phone-usb.sh` (the server
running in another terminal). The phone reaches the server through the cable.

`API_BASE_URL` is read at build time. Leave it out and the app asks for its
server on the sign-in screen instead, and remembers it: that is the build for
trying the app on a phone against a computer on the same Wi-Fi, whose address
is not known when the app is built (`make phone-apk`, then
`./scripts/phone.sh` for what to type). A build for a shop always names its
server, and never asks.

The browser build is different: there the page calls the API, so the API's
`CORS_ORIGINS` must list where the page is served from.

```bash
flutter test        # every test
flutter analyze
tool/layout_audit.sh  # every test again on a small phone: keyboard up, big text
flutter build apk --release --dart-define=API_BASE_URL=https://api.yourshop.et/api/v1
```

That is the app every shop has, and it never asks to read messages. With
`--android-project-arg ownersApp=true` it is the owner's app, which reads the
bank's messages as well: the part in `android/bank_messages`, left out of every
other build. [docs/payment-check.md](../docs/payment-check.md) says why there
are two.

`tool/layout_audit.sh` (`make test-mobile-layout` from the top) runs the
tests on a 360-wide phone with the keyboard up, then with the phone's text
set bigger, and lists every line of code whose screen runs off the bottom or
the side ("bottom overflowed by 227 pixels"). It should say everything fits.

## How offline works

A shop with no signal still has customers. The app is built so that selling
never depends on the network.

**What is held on the device**

- The session, so the app opens straight into work after a restart.
- The catalogue — names, prices, last-known quantities — refreshed whenever
  there is a connection. Quantities from the cache are labelled as last known;
  the server decides what actually fits the stock on hand. When the owner has
  the till suggest what goes with an item, each product's companions come
  with it, so the suggestions work offline too.
- The customer list (names and phones), so a credit sale can name its customer
  with no connection. Adding a *new* customer needs the server, because the
  sale must reference an id the server issued.
- An **outbox** of operations captured while offline.

**What is not held on the device**

Credit balances. Showing a stale balance to someone deciding whether to extend
more credit would be worse than showing nothing, so the credit screen asks for a
connection and says so.

**The conflict policy**

The server stays the authority. A sale captured offline is *provisional* until
the server accepts it, and the interface says so rather than implying it is
already in the books.

Every queued operation carries an idempotency key generated **when the operation
was captured**, not when it is sent. The server deduplicates on that key, so
replaying an operation it already accepted returns the same record instead of
creating a second one — which is what makes retrying after an ambiguous failure
safe.

On replay there are three outcomes:

| Outcome | What happens |
| --- | --- |
| Accepted | Marked synced, with the document number the server assigned. |
| Refused on its merits (4xx) | Marked **rejected** and shown to a person. Two phones both sold the last unit offline; the second now fails with `insufficient_stock`. The app never silently drops it and never invents a correction — what to do about a sale that cannot be posted is a business decision. |
| Could not reach the server | Stays pending, retried on reconnect and every two minutes. |

Sales replay strictly oldest-first, so the server draws stock down in the order
the shop actually sold.

Signing out keeps the outbox: unsynced work is not thrown away because someone
signed out. Each queued sale remembers who made it and in which shop, so on a
phone shared at the counter it goes out under its maker's name whoever is
signed in by then, and never to another shop: a sale from another shop waits
for somebody from its own, and one the person signed in may not send (a 403)
waits for somebody who may rather than being marked rejected. A sale also
carries the price charged on each line and, on the phone's own clock, when it
was made, when the price list came in and when it was sent, so the server
prices and dates it as made however late it arrives.

## Layout

```
lib/
  main.dart                     entry point, routes
  core/
    api_client.dart             HTTP, auth header, error mapping
    app_state.dart              session, cached catalogue, outbox wiring
    money.dart                  ETB, quantities, dates, due-date wording
    theme.dart                  colour and shape
    bank_messages.dart          the owner's app: what its Android part does
    voice.dart                  says aloud that money came in
    offline/
      outbox.dart               durable queue of captured operations
      sync_service.dart         replay, and the conflict policy above
      catalogue_cache.dart      local copy of the catalogue
  l10n/
    strings.dart                tr(), the languages, units of measure
    am.dart                     the Amharic, keyed by the English
  models/                       product, session
  screens/                      sign-in, shell, home, sale, stock, shop, credit, more, pending
  widgets/                      stat tiles, status chips, offline banner
test/                           widget and unit tests
```

## Languages

The app speaks English and Amharic. A phone set to Amharic opens in Amharic;
anyone can switch on the sign-in screen or under More → Language, and the
choice is kept on the phone.

Text on screen goes through `tr()`, keyed by its English:

```dart
Text(tr('Search stock'))
Text(tr('Added {name}.', {'name': customer.name}))
```

and its Amharic goes in `lib/l10n/am.dart`. Anything without Amharic shows in
English, never blank. `test/l10n_test.dart` fails if a `tr('…')` in the code
has no Amharic, or if a translation drops a `{placeholder}`.

- **Two meanings, one English word.** Add `|context` to the key:
  `tr('Change|money')` is the change handed back (መልስ), `tr('Change')` the
  button (ይቀይሩ). English shows only the part before the bar.
- **Counts.** `countOf(3, 'item')` gives "3 items" in English and "3 ዕቃ" in
  Amharic, which does not put a noun in the plural after a number.
- **Units.** `unitLabel(product.unitOfMeasure)` turns kg, bag, pcs and the
  other common units into Amharic; a unit a shop typed itself is shown as typed.
- **People.** Customers and suppliers are spoken of in the polite plural
  (ዕዳ አለባቸው), which is how a shop talks and leaves no gender to guess.
- **Not translated here:** names, notes and anything else people type, and
  messages written by the server, which arrive in English.

## Fonts

Noto Sans and Noto Sans Ethiopic are bundled rather than fetched from a CDN.
Two reasons, both specific to this product: shops work on intermittent
connections, and Amharic needs Ethiopic glyphs that a Latin-only default font
does not carry. Without this the app renders *no text at all* when the font CDN
is unreachable — which is exactly the situation it is built for.
