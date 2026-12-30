# Decisions register

PRD section 25 lists twelve open decisions. None of them could be invented, so
each one below records **what the system does now**, whether that is a safe
default or a placeholder, and what still needs an answer from the business.

The rule applied throughout: where a decision was unresolved, choose the
behaviour that is conservative, visible and reversible, and make it
configurable rather than assumed.

## Needs a business or legal answer before production

These are not technical questions and the code cannot settle them.

| # | Question | What the system does now | What is needed |
| --- | --- | --- | --- |
| 1 | Tax, VAT, invoice and receipt requirements | Tax is a per-product rate with a business-level default, applied after discount. No VAT claims are made anywhere. | Confirmed Ethiopian VAT registration thresholds, invoice format and receipt wording, from a qualified local adviser. Do not claim compliance until then. |
| 2 | Hosting, data residency, privacy obligations | Self-hosted PostgreSQL; file storage behind an interface with a local-disk implementation. | A decision on where data may live, and what the retention and deletion policy is. |
| 3 | Email delivery, Telegram integration, delivery guarantees | `EmailSender` logs instead of sending, so nothing depends on a provider. Telegram sharing is a prepared share URL the user sends themselves, not a bot. | Choice of email provider, and whether Telegram should become a bot integration. |
| 4 | Trial length, plan limits, prices, grace period | 14-day trial, changeable per business by a platform admin. Plan limits on branches, staff and products are enforced: `None` means unlimited, a business on no plan has no caps, and a business pushed over a cap by a downgrade keeps everything it has — only the next addition is refused. | Commercial decisions on pricing, the numbers themselves and the grace period. |

## Decided, with a documented default

| # | Question | Decision taken | Why | How to change it |
| --- | --- | --- | --- | --- |
| 5 | Can stock go negative, and who approves? | **No by default.** A sale that would drive stock below zero is refused with the available quantity in the message. A business can enable it as an explicit setting; every negative posting is then audited. | Silent negative stock hides a counting problem and corrupts valuation. Refusing is recoverable; a wrong balance is not. | `allow_negative_stock` on the business; changing it is audited. |
| 6 | How are shared purchase costs allocated? | **By value** by default, **by quantity** as an option. The method used is stored on the purchase. Rounding differences go to the largest line so the parts always sum to the total. | By value suits transport on mixed-value loads; by quantity suits uniform goods. Recording which was used means a landed cost can always be explained. | `cost_allocation_method` per purchase. |
| 7 | Does a credit sale need a named customer? | **Yes by default.** Anonymous credit can be enabled per business. | A receivable with no counterparty cannot be chased. Businesses that genuinely sell on trust to regulars can opt in. | `require_customer_for_credit` on the business. |
| 8 | Overpayment, refund, cancellation, reversal policy | **Overpayment is refused** and the error states the exact balance. A payment recorded in error is *reversed*, not deleted: the row stays, marked reversed with a reason, and balances recompute. A sale is *voided*, not deleted, with compensating stock movements and a reason. A credit balance is *cancelled*, not removed. | The PRD requires that financial history is never silently discarded. Refusing overpayment surfaces the mistake at the moment it is made. | Overpayment can be allowed per payment by a user holding `credit:limit_override`. Returns are now a first-class flow — see below. |
| 9 | Can quotations be accepted online, and does that affect stock? | A customer can accept or decline through the share link. Acceptance **records intent only** — no sale, no reservation, no stock movement. A separate, explicit conversion posts the sale. | The PRD is firm that a proforma must not be treated as a sale. Reserving stock on acceptance would let anyone with a link deplete availability. | Reservation would need a decision on how long a hold lasts and who may release it. |
| 10 | Do transfers need dispatch and receipt confirmation? | **Yes.** A transfer is drafted, dispatched (stock leaves the source) and received (stock arrives at the destination). Receiving less than was sent posts the full dispatched quantity in and an explicit **loss** movement out at the destination, so the missing units are a traceable ledger row rather than a note, and the destination holds exactly what was counted. | Stock in transit is real. Moving it in one step hides losses between branches; a shortfall that is only a note is invisible to stock reports. | Single-step transfer would be a new endpoint, not a change to this one. |
| 11 | Supported spreadsheet formats, limits, duplicate matching | `.xlsx` and `.csv`, up to 5,000 rows per file. Duplicates are matched on SKU and barcode within the business and flagged, not merged; a matching name with no code is reported as a *possible* duplicate. Nothing is written until every row has been validated. | Matching on name alone would merge genuinely different products. Reporting and letting the user decide is safer than guessing. | `MAX_IMPORT_ROWS`; the matching rules live in `validate_import`. |
| 12 | Ethiopian calendar interaction model | **Not implemented.** All dates are stored as Gregorian, in UTC for timestamps and as plain calendar dates for due dates. Every calendar question — today, due today, report days — is asked in the **business's timezone** (`Africa/Addis_Ababa` by default), not the server's. | The PRD asks for it to be "designed carefully". A half-done calendar that shifts a due date by a day is worse than none. Getting the storage and the timezone right first means an Ethiopian-calendar display can be added without touching stored data. | Add a display-layer conversion; storage should not change. |

## The offline conflict policy

The PRD puts offline-first in V2 and does not say what should happen when two
devices disagree. Offline **sale capture** is now built, so that question needed
an answer. The one taken:

| Question | Decision | Why |
| --- | --- | --- |
| Is an offline sale final? | No — it is **provisional** until the server accepts it, and the interface says so. | A sale that has not reached the business records is not in the books, and pretending otherwise is how stock and cash drift apart. |
| Two phones sell the last unit offline; what happens? | The first to sync wins. The second is refused with `insufficient_stock`, marked **rejected**, and shown to a person. | The server is the only place that knows real stock. The app never silently drops the sale, and never invents a correction: what to do about a sale that cannot be posted — refund, back-order, or sell something else — is a business decision. |
| Could a retry post the same sale twice? | No. The idempotency key is generated when the sale is **captured**, not when it is sent, so every replay carries the same key and the server deduplicates. | This is the guarantee that makes retrying after an ambiguous failure safe. |
| In what order do queued sales replay? | Oldest first, strictly. | So the server draws stock down in the order the shop actually sold. |
| What is cached for offline use? | The catalogue and the session. **Not** credit balances. | A stale balance shown to someone deciding whether to extend more credit is worse than showing nothing. |
| Does signing out discard unsynced work? | No. It stays on the device and replays after signing in again. | Unsynced work is the shop's money. |

What is deliberately **not** offline: receiving, transfers and stock counts.
Those are usually done at a desk, and each needs its own conflict answer rather
than being swept in by analogy.

## The returns policy

A sale could only be voided in full, so a customer bringing back two of five
bags had no path. Designing returns meant answering these, and the answers are
what the code does:

| Question | Decision | Why |
| --- | --- | --- |
| Does a return edit the sale? | **No.** It is its own numbered document (`SR-2026-000001`) against the sale. | The sale's prices, discounts, tax and cost snapshots are what was agreed. Editing them would rewrite history and change past profit reports. |
| What is a return worth? | What the customer paid for those units, carried from the sale's own line — never recomputed from the catalogue. | The price may have moved since. Refunding today's price for yesterday's purchase is either a loss or a short-change. |
| Part of a line? | Yes, any quantity up to what is still unreturned across every earlier return. | A customer returning two of five bags is the ordinary case. |
| Does rounding drift over several returns? | No. Pro-rata for a part return, but the return that takes the *rest* of a line takes exactly what is left. | Returning a line in two goes must give back the same total as returning it in one. This is the same approach `allocate_shared_cost` takes. |
| Do the goods go back into stock? | Per line. Goods not fit to sell come back on the ledger and are then written off as a **loss**. | Consistent with the transfer-shortfall decision: a discrepancy gets a movement with a reason, an actor and a timestamp rather than a silent absence. The shop still owes the customer either way. |
| Cash or credit? | An outstanding balance on the sale absorbs the value **first**; only what is left is handed back. | Giving cash to someone who still owes money on the same sale pays them twice. |
| Can a refund exceed what was taken? | No. It is capped at the net money actually received for that sale. | The business cannot pay back money it never received. |
| How is a credit settlement recorded? | A `Payment` row with method `credit_note`, against the receivable only. | The single-payment-ledger rule still holds, and an honest method keeps it out of cash takings. It is deliberately not linked to the sale: the sale's balance already falls by the returned value, and counting it twice would look like overpayment. |
| Can a sale with returns be voided? | No, refused with the return numbers. | Voiding reverses the whole sale's stock and money; on top of a return it would reverse the returned units twice. |
| Who may take a return? | `sale:refund`. Owners and managers hold it; a salesperson does **not** by default. | A void and a return are different authorities. Whether a cashier may accept returns is a decision for each shop, made with a per-user grant. |
| What happens to reports? | Returns are shown as their own figures — count, units, value, cost — beside what was sold, and profit takes back both the revenue and the cost of the returned units. | Netting them silently would leave a reader unable to tell a quiet month from a month of returns. Taking back only the revenue would understate profit as badly as taking back neither. |
| Which day does a return belong to? | The day the goods came back, not the day of the sale. | That is when the money moved. |

## The marketplace policy

The platform went from "software each shop runs" to "one website where a buyer
sees every shop". That raises questions a single-tenant system never has to
answer:

| Question | Decision | Why |
| --- | --- | --- |
| Does the marketplace take orders and payment? | **No.** A buyer asks for prices; every deal closes at the shop. | Direct checkout needs a payment gateway, escrow, settlement, commission accounting and refunds routed across vendors. It is a different product with real money-handling risk, and Ethiopian wholesale already works by asking for a proforma. |
| How does a product get listed? | A new shop is on the marketplace from sign-up, and a product it puts in its online shop is listed with it. A new product goes into the online shop unless whoever adds it switches that off. The owner can take the whole shop off the marketplace with one switch, or one product. | A shop that has to find two switches before anyone can see its goods mostly never does, and a marketplace with empty shops in it helps nobody. Keeping something back is the exception, so it is the thing that takes a tap. Shops that already exist keep what they chose: a default decides new rows only, and nobody is opted in by a migration. |
| Is listing separate from publishing your own page? | **Yes**, two independent flags. A shop may do either, both or neither. | Running a branded shop page and appearing in a marketplace are different commercial decisions. |
| Can the marketplace read across shops? | Yes, in exactly one module, through a projection that cannot reach a cost, a customer, a credit balance or a stock quantity. `tenant_query` names that module as its only exception. | The isolation discipline survives only if the exception is single-sited and visible from the rule. A second crossing is the signal to widen the projection, not to add one. |
| Does the marketplace show stock? | A boolean, never a number. | A rival could otherwise watch a shop's quantities by polling. A buyer deciding whether to ask only needs to know there is some. |
| Are suspended or lapsed shops listed? | **No.** A shop that cannot post cannot answer a request. | Listing one sends buyers to a dead end and makes the platform look broken. |
| Does a shop learn who else was asked? | **No.** It is told the request came from the marketplace — which fairly implies competition — and nothing more. | Who a buyer is canvassing is the buyer's business. Nothing joins from a quotation to its siblings. |
| Can a buyer accept one shop and decline another? | Yes. Acceptance is per shop, on that shop's own proforma. | That is the point of asking several. |
| How is a cross-shop request numbered? | A random reference (`MR-2026-DEDDPF`), not a sequence. Each shop's own proforma keeps its sequential number. | A shared sequence would serialise every shop on the platform behind one lock, and a sequential public reference would tell anyone who asked for two how many requests the platform handles. |
| What happens when a buyer withdraws? | Proformas no shop has answered are cancelled; ones already sent are left for the buyer to decline individually. Both are written to each shop's own audit log. | Silently cancelling work a shop has already done would be rude. |
| Who may list a product on the marketplace? | `shop:manage`, by whichever route — the dedicated toggle or the generic product update. | Listing publishes to a platform-wide audience, which is a shop-level decision rather than a catalogue-editing one. Gating only the dedicated endpoint would make the gate decoration, since `product:manage` could flip the field through a `PATCH`. |
| Does a request reserve stock? | **No**, exactly as for a single-shop request. Only a shop converting its own proforma to a sale moves anything. | Unchanged from the existing rule, and the reason is the same: anyone with a link could otherwise deplete availability. |

## The billing policy

The platform charges shops for the software. That raises questions the PRD left
open, because it only asked for subscription *state*, not subscription money:

| Question | Decision | Why |
| --- | --- | --- |
| Does the platform take payment online? | **No.** A payment is recorded by the platform owner after the money arrives — telebirr, CBE Birr, a bank deposit, cash. | The same reasoning as the marketplace: a gateway means settlement, refunds and reconciliation, and Ethiopian B2B software is paid for by transfer and confirmed by hand. Recording what arrived is the honest model of what happens. |
| Is a credit note a way of paying? | **No**, refused with the methods that are. | It offsets a receivable inside a shop's own books. No money reaches the platform, so counting it as payment would overstate collection. |
| Where does the money live? | In `subscription_invoices` and `subscription_payments`, beside `subscriptions`. Neither is tenant-scoped. | It is money between the platform and the shop, not inside the shop's books. A shop's sales ledger has nothing to do with what it owes for the software. |
| Is an invoice's status stored? | **No.** It, and what is paid and owed, are summed from the payment rows on read. | A stored status would need rewriting on every payment and again every midnight as invoices fell overdue, and would be wrong in between. One invoice a month per shop means there is nothing to optimise. |
| What happens to a mistake? | A payment is reversed and an invoice voided; neither is deleted. An invoice with payments against it cannot be voided until they are reversed. | What was recorded, and then corrected, has to stay readable. Voiding an invoice with money against it would leave that payment belonging to nothing. |
| Can a voided period be billed again? | **Yes** — the unique index is partial (`WHERE voided_at IS NULL`). | Voiding is how an error is undone. A plain unique constraint would make the error permanent. |
| How are invoices numbered? | Sequentially per shop, like that shop's own documents: `SUB-2026-000001`. | A platform-wide sequence would serialise every shop behind one lock. Each shop seeing its own series is also what a shop expects of a supplier. |
| Does paying restore access? | Paying in full extends the period and lifts read-only. It never lifts a **suspension**. | A platform whose sanctions can be bought off has no sanctions. The money is still recorded and the period still extends — the shop did pay — but readmission is a deliberate, audited judgement. |
| Does reversing a payment cut a shop off? | **No.** The invoice goes back to owing; the daily lapse run decides access on the period's terms. | A bookkeeping correction is not a judgement about a shop. |
| What happens when a paid period runs out? | Read-only, exactly as a lapsed trial. Nothing is deleted. | Without it, a shop that stops paying keeps the service for good. With any harsher rule, billing would become a reason to destroy someone's records. |
| Does the billing run or the lapse run go first? | Billing, then lapsing. | A shop should be asked for the next period while it still has service, and should always have an invoice waiting that it can pay to come back. |
| Is a shop on no plan billed? | **No**, it is skipped and the reason is reported. | There is no price to charge. Inventing one is worse than raising nothing. |
| Is a trial charged for? | No. The first invoice starts the day after the trial ends. | A trial is service already given. A shop is never charged for days it was given free. |
| How does a shop pay? | It chooses one of the plans on offer, pays into an account the platform lists, and sends a photo or PDF of the slip from the web or the phone. The platform owner checks the account and approves or rejects it on the Payments page. | Still no gateway, for the reasons above; the slip only saves the shop a phone call and the platform owner the typing. Approving raises and pays an invoice through the ordinary records, so renewal and lifting read-only happen in the one place they already did. |
| Does sending a slip unlock the shop? | **No.** It stays read-only until the slip is approved; every page says the payment is being checked. | A slip is a claim, not money. Letting a shop record again on a picture would make read-only something a photo of any slip lifts. Shops are told it usually takes under a day, so the queue has to be worked daily. |
| Who may send one, and how many? | The owner only, while read-only too, and one waiting at a time. | Paying for the business is the owner's decision; read-only is when a shop needs to pay; one at a time stops the platform owner hunting for the same money twice. |
| What price is a slip checked against? | The plan's price for the chosen length when the slip was sent, copied onto it with the length. | A price changed while a slip waits must not turn a correct payment into a short one. |
| What does a rejection do? | The shop is told why, in the platform owner's words, on its plan page and as a notice, and can send another. Nothing about its access changes. | The commonest reason is a part payment or a slip that cannot be read; the shop needs to know which to fix it. |
| What if the shop was already billed? | Approving pays an unpaid invoice for the same plan and amount that has not ended yet; otherwise it raises one. An unpaid invoice for the same days that the shop chose against — the month the billing run asked for when it paid for a year, or another plan — is voided as replaced by the slip, provided nothing was paid against it. One part paid is left for the platform owner to settle on the billing page, and the console says what was replaced. | Paying the billing run's invoice avoids billing twice. The slip says what the shop chose to pay for, and voiding an invoice with nothing paid against it moves no money; making the platform owner void it by hand would be the same act with more steps. Money already against an invoice is never moved by a guess, and the plan must match as well as the amount because a length's price can equal another plan's month. |
| Are plans ever deleted? | **No**, retired: a plan no longer offered stays on the shops already on it and on their invoices. A new price applies to the next slip and invoice only. | Invoices name the plan they were raised for, and shops on a retired plan keep what they agreed to. |
| Can a shop pay for longer than a month? | **Yes**, for 3 months, 6 months or a year, where the plan has a price for that length. A blank price means the plan is sold by the month only. Each card shows what the length saves against paying monthly. | Paying once a year is fewer trips to the bank for the shop and fewer slips for the platform owner to check; the saving is the reason to do it. A price per length, rather than one discount rate, lets each plan be offered only the ways the platform owner wants. |
| How long is a longer period? | Calendar months: a year moves the paid-until date to the same date next year, and three months move 27 January to 27 April. A single month stays 30 days. | A shop that pays for a year expects it to end on the same date next year, not five days early after twelve 30-day blocks. A month is left at 30 days so no shop already paying monthly sees its dates move. |
| What is billed next? | The length the shop last paid for, at that length's current price. If that length is no longer offered, the shop is billed by the month. | A shop that chose a year chose to pay yearly; asking it for a month would undo that. Falling back to the month never invents a price. |

## Paying for an order

| Question | Decision | Why |
| --- | --- | --- |
| Is there a payment gateway? | **No.** The buyer transfers and sends the slip; the seller checks their account and confirms. | That is how this trade already works. A gateway means settlement, refunds and reconciliation, and Ethiopian card rails are not where the money moves. |
| Does a slip post to the books? | **No.** It is a claim. The money goes on the sale through the existing payment flow. | One path by which value enters a ledger. Otherwise anyone with a share link could write to a shop's books by uploading a picture. |
| When can a buyer send one? | Only once the seller has priced and sent the proforma. | Before that there is no amount, so there is nothing to pay. |
| Who decides whether the screen offers it? | The server, through `can_send_payment`. | The screen had worked it out from "are amounts visible", which is true for an unpriced request at a shop that shows prices — so it offered a form the server refused. |
| Is the slip public? | **No.** Private asset, served through the shop's own session. | It is somebody's banking document. |
| What may be uploaded? | A photo or a PDF, up to ten per proforma. | A slip is a picture of a slip. The ceiling is so one link is not a way to fill a shop's storage. |

## The platform console

| Question | Decision | Why |
| --- | --- | --- |
| Does the operator sign in with a shop account? | **No.** A separate account, a separate endpoint, and a separate token key in the browser. | They are different identities against different tables (PRD 5.2). Sharing a token would mean signing into the console takes over whatever shop session is open in the same browser — silent, and bad. |
| Can the console act as a shop? | Only through support access: short-lived, read-only, and recorded in that shop's own log with the reason before any token is handed back. | A platform owner who can quietly become a shop is indistinguishable from one who has. |
| Does the console look different from a shop? | Yes — its own band, header colour and a footer saying what it is. | Both can be open at once, and a status change here shuts a real business out. |
| What happens to a switch nothing reads? | It is refused. Only keys in the registry can be set. | The feature-flag table was write-only for its whole life. A switch that looks like control and is not is worse than no switch. |
| What is a flag with no row at all? | Its documented default, never "off". | An empty table must not disable registration or the marketplace. |
| Which wins, the shop's flag or the platform's? | The shop's. | So that "closed, except for this one" can be said. |
| Does closing registration affect shops that exist? | **No.** It only turns away new sign-ups. | They have already registered; taking their service away would be a different decision, and a much larger one. |
| Can one key mean different things at platform and shop level? | **No.** `marketplace_open` pauses requests platform-wide; `marketplace_listed` decides whether a shop takes part. | One key doing two jobs is how the per-shop value ended up settable and never read. A switch is only checkable if it means one thing. |
| Does pausing a shop change its own marketplace opt-in? | **No.** The operator's switch and the shop's choice are separate rows. | Rewriting the shop's decision would lose it, and it would have to be guessed at when the pause was lifted. The shop's setting is waiting, unchanged. |
| What does a buyer see when a shop is paused mid-basket? | The same "no longer available" message as for anything else that has gone. | The basket lives in their browser and may be days old; a shop being paused is no different from a product being unlisted. |

## Packs and measured units

A shop buys soap by the carton of 24 and sells it by the bar, or the whole
carton to a trader; it buys sugar by the 50 kg sack and sells it by the kilo,
or 50 birr's worth.

| Decision | Reasoning |
| --- | --- |
| Stock is always counted in the product's own unit; a pack is so many of it | One count per product, whatever it was bought or sold in. A carton is 24 bars on the shelf, and the low-stock warning, the reports and a stock count all speak bars. |
| A line keeps what was agreed: 2 cartons at 550 | The sale, purchase or return line stores the pack's name and size beside the quantity and the price, so the receipt reprints as it was sold even after the pack is renamed, resized or removed. Stock moves by quantity × size. |
| A pack sells for its own price, or its pieces' | A carton with no price of its own sells for 24 × the bar price. Most wholesale cartons are cheaper than their bars, so the pack's price is one field away in the product form. |
| Cost on a line is per what the line counts; the stock ledger keeps cost per piece | Quantity × unit cost is then the line's cost whichever unit it was sold in, and the average cost stays per piece. A pack remembers what one last cost, so the next delivery starts from the carton's own price rather than 24 rounded piece costs. |
| Barcodes are unique across products and packs | A scan has to find exactly one thing: the bar, or the carton it came in. Scanning a carton's own code adds the carton. |
| Part of a pack can come back | Six bars out of a carton come back at six 24ths of the carton's price; whole cartons come back as cartons. The last return of a line takes exactly what is left, so the parts add up to the sale to the cent. |
| Quantities hold three decimals and round half up on the way in | A gram in a kilo, a millilitre in a litre. The phone and the web round the same way, in whole numbers, so 50 birr of sugar at 45 is 1.111 kg costing 50.00 on the screen and on the server alike. |
| Weighed and measured units are asked, not counted | For kg, g, litre, ml, metre and cm the till asks how much, by weight or by money, starting from 1. Everything else is one tap per piece. |
| Transport shared "by quantity" is shared per piece | A carton of 24 carries 24 pieces' share, not one. |

## Price limits

The discount limit used to look only at the discount box. A price typed lower
slipped past it: straight at the API from the till, and in the web's proforma
editor, whose price then carried into the sale.

| Decision | Reasoning |
| --- | --- |
| A price typed below the shop's own is a discount | What a line gives away is the price cut and the discount together, measured against the shop's price for one of what is sold (the pack's, for a pack). Above the limit only someone with `discount:approve` can give it, and the sale line records who. A price typed above the shop's is not a discount and is left alone. |
| The limit is the product's own, else the shop's | Neither app ever had a field for a product's limit, so in practice no shop had one. The owner now sets one limit for the whole shop in Settings (web) or Shop details (phone); a product's own limit, still set through the API, wins where it has one. Empty means no limit, which is how every shop worked before. Changing it needs `settings:manage` and is logged. |
| A lower tax needs the same permission | A tax rate below the product's own lowers what the customer pays just as surely as a lower price does. |
| Every line below the shop's price or tax is logged | `sale.below_price` and `quotation.below_price`, with the shop's price, the price charged and the tax, whoever allowed it — also where there is no limit, so the owner can see it happened. |
| A proforma is checked when it is saved, and honoured when it is sold | The promise to the customer is made when the proforma is priced, so that is where the limit applies. The line keeps the shop's price it was checked against; turning it into a sale charges what was promised even if the price has gone up since, and needs no manager for a price a manager agreed. A salesperson can still change quantities or the delivery address on it; lowering a price or adding a discount is checked again. |
| A proforma from before the check is checked when it is sold | Its lines have no shop's price kept, so the price is held to the limit against today's price, by whoever sells it. Its tax is what it said, and is not questioned. |
| A proforma carries the shop's own tax | Decision 1 says tax is per product with a business default; the proforma used only the product's own rate and so left the shop's default off. It now takes the same tax a sale of the same thing would. |

## Phone app versions

| Question | Decision | Why |
| --- | --- | --- |
| How does the server know an app's version? | Every request carries `X-App-Version`, e.g. `0.2.0+2`. `lib/core/version.dart` says it, and a test fails if it disagrees with `pubspec.yaml`. | A minimum is only enforceable if every request says where it came from. |
| Who decides which versions may be used? | The platform console: a minimum, a latest release, versions to stop outright, and a download link. Empty refuses nothing. | Stopping a broken or outdated app has to be possible without a new server release. |
| What does a refused app see? | A screen in place of everything else: get the new one, install it over this one, do not delete this one first. A newer version that is not required yet is only a dismissible line on Home. | Nothing else may be used, but nothing is lost: unsent work stays queued and the new version sends it. Deleting the app first is what would lose it, so the screen says so. |
| What about sales waiting to be sent? | They keep their place. "Update required" is not a refusal of the sale. | Marking them refused would ask a person to deal with sales that were never wrong. |
| What about builds from before the app said its version? | They are recognised by Dart's own `User-Agent`, count as the oldest version, and are refused as a session that has ended (401) with the update sentence. | That is the one refusal those builds handle without marking a queued sale as refused: they keep their work through signing out, and show the server's sentence when signing back in fails. |
| Can the web app be stopped? | **No.** A request without a version, from a browser or a script, is never checked. | The web app is always the current one; the version gate is for code in people's pockets. |
| How fast does a change reach phones? | Within 30 seconds: each server process reads the policy at most that often. | One read per request would be wasteful; a long cache would leave a broken version running. |
| In which order are releases made? | **The server first, then the app.** | The server ignores fields it does not know. A new app talking to an old server would have its new fields dropped without an error — a carton sold as one piece. |

## A shop's logo

| Question | Decision | Why |
| --- | --- | --- |
| Where does it show? | At the top of the proforma the customer opens from the shop's link, on screen and when printed; at the top of the receipt, on the web (and on paper) and on the phone; in the online shop's own header; and beside the shop's name in the marketplace. | Everywhere a customer meets the shop. The phone's receipt copied as text cannot carry a picture, so it stays the shop's name. |
| How big is it there? | A fixed height and its own width: the header, the receipt and the "Sold by" line each set a height, and a logo keeps its shape within a maximum width. | Square marks and long wordmarks both stay readable; squeezed into a square box, a wordmark smears. |
| Who can change it? | Whoever may manage the business: the owner. On the web in Settings, on the phone in Shop details. | It speaks for the shop to every customer. |
| Is it public? | Yes, like a product photo: served by an unguessable id, and only because it is flagged public. | A customer opens a proforma without an account. |
| What kind of file is it? | What its first bytes say — PNG, JPEG or WebP — whatever the upload claimed. Anything else is refused. | A phone often sends no type at all, and a file that only claims to be a picture must never be served as one. SVG is not taken: it can carry script. |
| How big? | At most 2 MB, and both apps shrink a picture to 600 pixels before sending it. | A camera photo would make a slow proforma for a customer on mobile data. The server has no image library, so the shrinking happens where the picture is chosen; the limit catches anything that slipped past. |
| What happens to the old one? | Its file is deleted when a new one replaces it, or when the logo is removed. | Nothing keeps serving a logo the shop has taken down. |

## A new shop's phone number

| Question | Decision | Why |
| --- | --- | --- |
| Which numbers can an account have? | An Ethio Telecom (09…) or Safaricom (07…) mobile number: nine digits after +251, starting 9 or 7, typed any usual way (0911 22 33 44, +251 911 22 33 44, 911223344). A landline or a foreign number is refused at sign-up and when a worker is added. Signing in still takes whatever number an account already has. | Only a mobile can receive the code, and a number that cannot be typed again cannot be signed in with. 07 is the prefix the regulator gave Safaricom; 09 is Ethio Telecom's. |
| Does the prefix say which network a number is on? | No: it says which network gave the number out. A number moved to the other network keeps its prefix, so both are accepted alike and the network is never used for anything but a hint. | Number portability. |
| When is a code asked for? | While the console's "verify phone at signup" switch is on. It starts on only when an SMS provider is set (`SMS_PROVIDER`), and the console can turn it either way. | With the `log` provider a code reaches only the server log: starting on there would make sign-up impossible. |
| How does the code work? | Six digits, for 10 minutes, once. Five wrong tries end it. One code a minute and five a day per number, and ten requests an hour per address. Kept only as a keyed hash. The right code buys a token good for 30 minutes, and the sign-up needs the token for the very number it signs up with. | Every SMS is paid for and a code can be guessed: both need limits. A copy of the database must not hold live codes. |
| What does the SMS say? | "Suqe: your code is 123456. It works for 10 minutes. Do not share it with anyone." In Amharic when the app or the page is in Amharic. | The person reads it on the phone they are signing up from. |
| What if the number already has an account, or sign-up is closed? | No code is sent: the first says an account with this number exists, the second that the platform is not taking new businesses. | No SMS is paid for a sign-up that cannot happen. |
| Which provider? | AfroMessage, behind a one-method `SmsSender`; `log`, the default, writes the message to the log. | An Ethiopian gateway that reaches both networks. `deploy/sms.sh` proves an account with one real message before anything depends on it: a code that never comes would shut every new shop out. |
| What about shops that already exist? | Nothing changes for them. New accounts record when their number was confirmed (`users.phone_verified_at`). | The check is for new sign-ups; nobody is locked out. |
| Do the apps know in advance? | Yes: `GET /auth/register` says whether sign-up is open and whether a mobile number is needed, so the form asks for one before it is filled in. A phone app talking to a server from before codes treats the missing call as "no code needed". | Being told at the end, after typing everything, is the worst moment to learn a field was needed. |

## Contacting a seller from the basket

| Question | Decision | Why |
| --- | --- | --- |
| What does a buyer see? | Beside the proforma request, a "Contact the seller" card. "View contact" shows the shop's phone number, which a phone dials when tapped, and a link to its Telegram when the shop has set a username. In the marketplace it is "Contact the sellers", one line per shop in the basket. | Some buyers want to ask first, or would rather talk than fill in a form. Behind a tap, so the page still leads with the request. |
| Where do the details come from? | The online shop's contact phone (it starts as the business phone) and its Telegram username: Online shop on the web, "How buyers contact you" on the phone's Shop tab. Both say why the Telegram name is worth setting. | The shop decides which number buyers call. |
| How is the Telegram name kept? | As the bare name. "@name", "t.me/name" and a full link are all taken and saved as "name"; a name Telegram would not accept (5 to 32 letters, numbers or _, starting with a letter) is refused when saved. One saved before this check is shown cleaned, or not at all. | Buyers tap a link built from it, and a wrong name is a link to nobody. |
| When are a marketplace shop's details fetched? | Only when the buyer taps "View contacts", one request per shop. | Most baskets never need them. |

## Online from the start

| Question | Decision | Why |
| --- | --- | --- |
| Is a new shop's online shop open? | **Yes**, from sign-up, at its own link. With no products yet it simply has nothing to show. The owner can close it in one tap (Online shop on the web, the Shop tab on the phone). | A shop that has to find a switch before anyone can see it online mostly never does. |
| Is a new product in the online shop? | **Yes**, unless whoever adds it switches that off: on the web, a ticked "Show it in your online shop" box; on the phone, the same switch under More details, on to start with. A product added by someone who does not run the online shop, or brought in from a spreadsheet, goes online too. | What a shop sells is what it wants seen. Keeping something back, like the shop's own carrier bags, is the exception. |
| And on the marketplace? | While the shop is on the marketplace (on for a new shop), a product in its online shop is listed there too, as before. | One decision a seller thinks they are making: "put this up for sale online". |
| What about a product with no price, or none in stock? | Shown, as "ask for price" or as out of stock; the shop's own setting can hide all prices. Never a cost or a stock quantity. | The storefront already showed these honestly; nothing new is exposed. |
| What about shops and products that already exist? | Unchanged. A default decides new rows only. | Nobody's choice is rewritten by an update. |

## Purchases and expenses

| Question | Decision | Why |
| --- | --- | --- |
| What is a purchase, and what is an expense? | A **purchase** is goods bought to sell: saving one puts the stock on the shelf at once, at its landed cost. An **expense** is money spent that bought no stock: rent, wages, transport, tea. | The two answer different questions. A purchase changes what the shop holds; an expense is what running the shop cost. |
| How is a purchase found again? | By its number, `P-2026-000014`, given when it is saved. The number is on the stock movements it made and on what is owed to the supplier. The Purchases list (web and phone) finds one by that number, by part of the supplier's name, or by the number on the supplier's own invoice. | Somebody holding a delivery note remembers the supplier or their invoice, not our number. |
| Who sees purchases? | Whoever has `purchase:view` and `cost:view`, as before: a purchase is a cost document. Someone who may record purchases but not see costs is told so, and can still record one. | Recording a delivery does not need the history of what was paid for everything else. |
| What can an expense be for? | A short fixed list: rent, salaries and wages, electricity and water, phone and internet, transport and loading, tea and food, taxes and fees, repairs, shop supplies, other. "Other" needs a word on what it was. | Totals only compare when every shop and every person says it the same way. A free-text category list grows a new spelling of "transport" each week. |
| Who writes expenses down, and who sees them? | Everybody may write one down (`expense:create`: owner, manager, salesperson, stock user). The owner, and a manager for their branches, sees every expense and the totals (`expense:view`). Anyone else sees only what they wrote down. | The person who paid the porter is the one who knows. The totals are the owner's question. |
| Can an expense be changed? | No. A mistake is **cancelled with a reason** by whoever wrote it down or by someone who sees all expenses. It stays in the list, struck through, with who cancelled it and why, and leaves every total. | Like a voided sale: the record of what was said, and who took it back, stays. |
| Which day does it count on? | The day it was spent, in the shop's own calendar. It can be dated back up to a year, never ahead. Left unsaid, it is the server's today, so a phone with a wrong clock does not move it. | Rent paid on the 1st and written down on the 3rd belongs to the 1st. |
| How was it paid? | Cash, Telebirr, CBE Birr, a bank transfer and so on, recorded on the expense. Never a credit note. It is not written to the payments ledger. | A credit note is the shop's promise to a customer, not money. The payments ledger is money in and out against sales and purchases; expenses are reported on their own. |
| Where do the totals show? | On the Expenses page and screen: what was spent in a period, by what it went on, by person, by branch and by how it was paid. The sales report also shows the period's expenses and **profit after expenses** (gross profit less expenses) to whoever may see both. | "Did we make money this month?" needs both halves on one page. |
| What about shops that already exist? | The migration gives their roles the two new permissions, as a shop registering today gets them. | Otherwise nobody in an existing shop, the owner included, could write an expense down. |

## Support contact and the tax line

| Question | Decision | Why |
| --- | --- | --- |
| Where is support's phone number kept? | In the platform console, *Settings → Support and legal*: who runs Suqe, a support phone, a Telegram username and an email, in one record. `GET /app/about` hands it to anybody, signed in or not, with the links to the privacy policy and terms. The phone app keeps the last copy for when it is offline. | A new number must not wait for a new app. |
| Where is it shown? | On sign-in and the password pages, under More (web and phone), and in the privacy policy and terms. Where none is set, nothing is shown. | Messages already said "call Suqe support"; now they can say how. A line naming no way to reach anybody helps nobody. |
| What does a receipt say about tax? | "This is not a tax receipt." on every receipt (on screen, printed, copied), and "This is not a tax invoice." on a customer's proforma. The console can turn both off. | Until an accountant has said what an Ethiopian receipt must carry, a paper from Suqe must not pass for one. |

## A forgotten password

| Question | Decision | Why |
| --- | --- | --- |
| How does somebody choose a new one? | *Forgot your password?* asks for the phone number and sends a code by SMS; the code and the new password then sign them straight in. Codes are the sign-up codes' kind: six digits, ten minutes, five wrong tries, one a minute, five a day per number, and a count per address of their own. | Most accounts have a phone and no email. The SMS code system already existed for sign-up. |
| Who is sent a code? | Only an account that can already sign in: active, with a password. Somebody invited who has not joined yet is told to use the owner's code, as sign-in tells them. The reply is otherwise the same whether or not the number has an account. | Codes cost money and reach a stranger's phone. |
| What happens to old sessions? | They end: each carries a mark of the password it was opened with. | Somebody who lost a phone expects whoever has it to be out. |
| And email? | Offered only where the server can send it (`SMTP_HOST`). Without it, a reset by email is refused (503) and the pages offer the phone only. | Saying a link is on its way when none can be sent leaves somebody waiting for nothing. |
| And with no SMS provider? | The pages say to call support, with the number from the console. The owner's code from the console (*Owner forgot their password*) and a staff member's code from the owner still work. | Before AfroMessage works, support is the way. |

## Deleting an account

| Question | Decision | Why |
| --- | --- | --- |
| Where? | More → *Delete your account*, on the web and in the app, and `/delete-account` on the web for somebody without the app. The password is asked for, and a box ticked. A support session cannot do it. | Google Play requires both ways in; Ethiopia's Proclamation 1321/2024 gives the right to erasure. |
| Somebody who works in a shop? | Deleted at once: phone number, email, password, invitations and codes go; they leave every shop and cannot sign in. Their name stays on the sales and records they made. | Those records are the shop's. A name that vanished from them would let anybody erase who did what. |
| A shop's only owner? | The shop is erased **30 days** later, unless the owner presses *Keep the shop* first. Its online shop closes at once, it is billed no more, every screen shows the day, and the console lists it. The owner keeps their account until then; their place in any other shop ends at once. A shop with another owner is not erased: the one who deleted their account simply leaves. | A mistake, or a staff member with the owner's phone, can still be undone, and the owner can take a copy of the records first. |
| What goes on the day? | Everything the shop kept, table by table, children first; its files; buyer requests sent to it alone; the accounts of staff who work nowhere else; and the owner's. | What the person asked for. |
| What stays? | A record in the activity log that the shop was erased, with its name, link, TIN, the dates, and the subscription invoices and payments it made. Copies in backups until they roll off. | The operator must keep their own accounts. A backup cannot be edited one shop at a time; it is replaced within `BACKUP_KEEP_DAYS`. |
| And for somebody who cannot sign in? | Support confirms it is them and runs `python -m app.manage erase-shop`, which erases at once and keeps the reason. | A lost phone should not trap a shop. |

## The privacy policy and terms

| Question | Decision | Why |
| --- | --- | --- |
| What are they? | Pages on the web app, `/privacy` and `/terms`, in English and Amharic, with the operator's name and contact from the console. Written from what the product really keeps and does. | Google Play requires a privacy policy; shops need to know the rules. |
| Are they final? | No: a first draft. A lawyer should read both languages before launch. | Neither this repository nor its author is a lawyer. |
| Where are they linked? | Sign-up ("By creating a business, you agree…"), sign-in, More in both apps, and the footers of every online shop and the marketplace. | Where somebody would look. |

## Paying two ways at the till

| Question | Decision | Why |
| --- | --- | --- |
| How is a sale paid two ways? | *Split the payment* adds a second way (part cash, part Telebirr); the web till takes up to three. Lowering one amount leaves the rest to the last; a bigger basket adds to the last; taking a way off goes back to paid in full. Each way is its own payment on the sale. | The server always took several payments; neither till offered them. |
| Where does change come from? | From the cash. Paid one way, the change comes off that way's amount whatever it is; paid several, only the cash rows give change, and change bigger than the cash is stopped at the till before anything is sent. | Nobody hands back change in Telebirr. |
| What is recorded when a bigger note is handed over? | What the sale is worth, not the note: 1,000 for a 720 sale is 720 cash with 280 change. | The web till used to send the note, which the server refused as an overpayment. |

## A phone shared at the counter

| Question | Decision | Why |
| --- | --- | --- |
| Whose is a sale the phone kept with no connection? | Whoever made it. Each queued sale remembers its maker and shop and names the maker when it is sent, under whoever is signed in by then. The server records that person as the seller, and as having taken the money; who sent it is in the activity log. | It used to go out under the next person to sign in. |
| What does the server check? | That the maker is, or was, on the shop's staff (an invitation never accepted is not), may sell, and may sell from that branch. Everything else is still checked against the person sending it, and discount limits hold for both. | The phone's word on who made it is believed only as far as it cannot widen anybody's rights. |
| And if the person signed in may not send it? | It waits for somebody who may, at best its maker, and is not thrown out: a stock keeper after the salesperson, say. The list of what waits says whose each sale is. | A refusal of the sender is not a refusal of the sale. |
| And a sale made in another shop? | It is never sent to the shop signed in now; it waits for somebody from its own. | It used to be sent there, refused, and could then be discarded. |

## A sale that arrives late

| Question | Decision | Why |
| --- | --- | --- |
| When is it dated? | When it was made. The phone sends its clock's time of the sale, of its price list, and of sending; the server corrects a wrong clock by the difference, believes it a week back at most, and never later than now. Older than a week, it is dated when it arrives. | A day's sales belong to that day. Phones' clocks are often wrong. |
| At what price? | At the price the customer paid, when that was one of the shop's prices between the phone's price list coming in and the sale. Every change of a product's or a pack's price is kept with the price before it (`price_changes`). A price the shop never asked is still a discount, held to the limits. | Judged by the price on the day it arrived, a raised price made the sale look short (refused for a walk-in) and a lowered one an overpayment. |

## Product photos from the phone

| Question | Decision | Why |
| --- | --- | --- |
| Who adds a photo, and how? | Whoever looks after products, from the product page on the phone: *Take a photo* or *From your photos*, and *Remove*. It is the photo the online shop shows. | Owners live on their phones, and every new product goes online. |
| Size? | Taken at most 1,200 pixels across at JPEG quality 80. | Small enough to send on mobile data; enough for a product card. |

## End of the day

| Question | Decision | Why |
| --- | --- | --- |
| What does it show? | For a day and a branch (or every branch in sight), each way of paying: taken at the till, debts paid back, given back, paid to suppliers, and expenses. For one branch, what should be in the drawer: what was in it that morning, plus cash in, less cash out. | No report said what should be in the drawer at closing. |
| What is kept? | A count: the morning's change, what was counted, what was expected and the difference, by whom and when; one per branch and day, a recount replacing it. The morning's change is offered again the next day. | The difference is the question an owner asks. |
| Who sees it? | The owner and managers (*see sales reports*), for their branches. | It is the shop's money. |

## The console's second step

| Question | Decision | Why |
| --- | --- | --- |
| What is asked after the password? | The six-digit code from an authenticator app (RFC 6238; Google Authenticator, Microsoft Authenticator, Aegis). The first sign-in shows a square to scan and asks for one code before anything opens. | The console reaches every shop. Text messages are not live yet, and a SIM can be taken over. |
| And a lost phone? | Eight recovery codes, shown once at setup, each opening the console once. With none left, `python -m app.manage reset-second-step --email …` clears it; the next sign-in sets the app up again. | The person running the server can always get back in; nobody else can. |
| What is kept? | The app's secret, sealed with the server's key; the last code taken, so none is taken twice; digests of the unused recovery codes. Every session carries a mark of the second step, so sessions from before it, or before a reset, end. | A copy of the database alone does not give the secret away. |

## What goes with what

| Question | Decision | Why |
| --- | --- | --- |
| What is shown with a product? | Up to six of the shop's other products, in this order: the ones the owner chose for it, in the owner's order; then what customers bought with it in one sale over the last 180 days, most often first; then the rest of its group, the shop's best sellers first. Never itself, nothing taken off sale, nothing twice. | The owner knows the trade; what sells together is the next best guide; the group gives a new shop with no sales something to show. |
| Where? | Under each product in the online shop, whenever there is something to show: only what the shop shows online, and not what has run out where the shop hides that. At the till, on the web and the phone, only when the owner turns on *Show related products at the till*, which starts off: after an item is found by name or barcode, a row of what goes with it, one tap each. | A buyer browsing is helped by it; a cashier with a queue may not want it, so that is the owner's call. |
| What does the till leave out? | What the basket already holds, and what has run out on the shelf selling. The row stays on the item that was found, so two or three can be picked in a row. It goes while the next search is typed or the money is typed, and when that item leaves the basket. | A suggestion is never in the way of the sale. |
| And offline? | With the switch on, the phone keeps each product's companions with the catalogue it already keeps, so the row works with no connection. | The till works offline, so this should too. |
| Who chooses? | Whoever may manage products: at most eight per product, in the product form on the web and the phone (*Show with this product*). Each change is in the activity log; a pick taken off sale later is dropped from the form. | The people who set the product's other details. |

## The payment check

What it does, and what leaves the phone, is in
[payment-check.md](payment-check.md).

| Question | Decision | Why |
| --- | --- | --- |
| Where does the news come from? | The bank's own message on the owner's phone. | telebirr and the banks offer a small shop no way to be told by a computer. The message comes already, free and within seconds. |
| Why a second app? | The app every shop has never asks for messages. The owner's app is the same app with that one part more. | Google's Play Protect stops an app from a website that asks for messages: with one app for all, no shop could install it. |
| Must the money be there to sell? | No. *Save without checking* always works, and the sale is on the evening's list. | Messages come late and phones run out of power. A till that cannot sell is worse than a payment looked for in the evening. |
| Whose money is it? | Alone in its amount and no older than 5 minutes, it is the customer's. Otherwise somebody taps the payer's name. | Asking each time would slow every sale; guessing between two would be wrong half the time. |
| What does a cashier see? | Money of the amount they ask for, by the name of who paid, from the last hour. | What else comes into the owner's account is the owner's business. |
| And with an iPhone? | The till asks for the number on the customer's phone, and refuses one this shop has taken before. | No app may read messages on an iPhone. An old message shown again is the commonest trick, and a number catches it. |
| Is the bank's receipt page asked? | Only by the cashier's own phone, by tapping a link. | telebirr's page answers only connections in Ethiopia, and a server that reads it for every sale would soon be shut out. |
| What is kept of a payer? | The name and the last four digits, with the sale. Without a sale, 90 days. | Enough to know a customer again; no more than the shop needs. |
| Is a stranger's message a risk? | A sender's name can be made up on some networks. The guide says to look in the account for a large amount. | It is no worse than a made-up picture held up at the counter, and much more work. |
| What says it aloud? | Clips of single words, put together on the phone, in Amharic and English. | Few phones have an Amharic voice, and most shops have no connection to spare for one. |

## The customer's debt page

What it does, and what is kept, is in [debt-page.md](debt-page.md).

| Question | Decision | Why |
| --- | --- | --- |
| Who writes to the customer? | The shop, from its own phone, by SMS or Telegram. Suqe prepares the words and never sends. | The PRD forbids messaging customers automatically. A message from a number the customer knows is read, costs the shop only its own SMS, and stays between the two of them. |
| How is the page opened? | By a link with 16 letters and digits drawn at random, without a sign-in. The shop can shut it, and the next message carries another. | A customer will not make an account to see what they owe. The link tells them no more than the shop would over the counter. |
| What is on it? | What they took, what they paid, what is left, the day to pay, where to pay, and how to reach the shop. No cost, no staff note, no other customer. | It must settle an argument, not start one: every line adds up to what is left. |
| What does a payment go to? | Everything they owe, what falls due first being paid first. More than they owe is refused. | A customer pays "for the ዱቤ", not for one sale. |
| When does money close a debt by itself? | When its sender can only be one customer who owes: the same person paid for them before, or two of three things agree, the end of the phone number, the name and the exact amount. The owner is told each time and can undo it. | One wrong guess costs trust twice, with who paid and with who did not. What is not sure waits for the evening. |
| Why wait 15 minutes, or 75? | A sale may be about to claim it at the till. An amount that is exactly what they owe waits as long as any other money; one that is not waits until a sale of that hour has had its turn. | Money for a sale must not vanish into a debt. |
| Is "I have paid" a payment? | No. It is a claim until the bank's number or somebody in the shop agrees. | Anybody can type a number. |
| Can the page's owner be told that it was opened? | The day and hour it was last opened, and nothing of the phone or the place. | It is worth knowing whether they saw it, and nothing else about them is the shop's business. |
| Who may change where customers pay? | The owner alone, and each change is in the shop's history with both numbers. | Whoever changes that number moves the customers' money. |
| Can the words be changed? | The last sentence, by the owner for everybody or by anybody for one message. The sum, the day and the link are the app's. | Each shop has its own manners; the figures have to be the books'. |
| What of a debt from before Suqe? | Written with its own day, without a sale or stock. Whoever wrote it can take it back within an hour; after that it is the owner's to cancel. | Without the notebook's debts the page is wrong from the first day. |

## The evening message

What it does, and what is kept, is in [evening-message.md](evening-message.md).

| Question | Decision | Why |
| --- | --- | --- |
| Why Telegram? | It is where owners already are, a bot is free, and a message may be as long as the day needs. | An SMS costs money every evening and holds two Amharic sentences. A notice from the app needs Google's service on every phone, and reaches only the phone the app is on. |
| And on a day Telegram does not open? | The same answer is a screen in both apps, and needs no bot. | Telegram has been blocked in Ethiopia before. |
| What does it say first? | One answer: all is good, or how many things to look at. | A phone shows only the first words, and a list of figures leaves the owner to find the fault. |
| When does it say "good"? | When something was checked and nothing is wrong. What nobody looked at is said to be not checked. | A "good" that means "we do not know" is worse than silence. |
| Whom does it name? | Nobody. The app says who cancelled a sale, once the reader has signed in. | It leaves for a company abroad and stays in a chat that others may open. And a name beside a sum that is short reads as an accusation. |
| Is the reader told what they did themself? | No. | They know, and a warning that is never news is soon not read. |
| Why not a webhook? | The worker asks Telegram for news. | A new server has no domain, and nothing more has to be open to the outside. |
| Whose bot is it? | The operator's own. The key is typed on the server, by `deploy/telegram.sh`. | One bot for all shops, and nobody in between who could read them. |
| Who connects a chat? | Whoever is signed in and may see the sales, with a number that works once, for 15 minutes. | Whoever finds the bot by its name learns nothing. |
| What if somebody else held the phone? | The person, and the owners, are told in the app whose Telegram it goes to, and can stop it. | A chat cannot prove who is reading. |
| What of a shop where nothing happens? | After three empty evenings it rests, and it comes back with the next sale. | Somebody on holiday should not have to block the bot. |

## Five items a day

What it does, and how the five are picked, is in [five-items.md](five-items.md).

| Question | Decision | Why |
| --- | --- | --- |
| Why five, and not the whole shop? | Five take two minutes, and can be done every day. | A full count takes a day, so it is done once a year. Then nobody can say when the goods went. |
| Who picks them? | The app, by chance, and only once somebody begins. | A list known in the morning says which shelf is safe today. And whoever picks their own counts the easy ones. |
| Is the number in the books shown? | Not before the first number, and after it only that it does not fit. | Whoever sees "18" types 18. |
| Why ask a second time? | Most first numbers that do not fit are a box behind another. | An owner who is told of ten wrong counts soon reads none. |
| Does a count change the stock? | No. Whoever may correct stock can do it with one tap, and what was missing is still told. | If counting put the books right by itself, the loss would be gone the moment it was found. |
| Who may count? | Everybody who sells or keeps stock. | The owner is not there, which is why they want to know. |
| Is it said who counted? | In the app, to whoever may see it, and never in the message. | As with the drawer: a name beside a missing item reads as an accusation. The count protects who works there as well. |
| Goods by weight, or 200 of one? | They are left out. | 24.300 kg never fits to the gram, and counting 200 is not a matter of two minutes. |
| Can it be got around? | Whoever may see the stock list can look the number up there. So the guide tells the owner to count the five themself now and then. | Hiding the stock from whoever sells would cost more than it saves. |

## The price warning

What it does, and the numbers it goes by, are in [price-warning.md](price-warning.md).

| Question | Decision | Why |
| --- | --- | --- |
| Which cost does a price stand against? | The last one paid, not the average of what is on the shelf. | The average says what was earned. The last cost says what the next one will take. |
| When is a price too low? | At or below the cost, always. Else once a quarter of the profit on one is gone. | So many percent of the cost would be silent about cement, where 2% is half of the profit, and loud about phone covers. A list of everything that moved is soon not read. |
| Which price is proposed? | One that earns the same share as before, made as round as the price is now. | It is the shop's own way of pricing, read from what it did. A price nobody would write is not used. |
| Does it change prices by itself? | Never. One tap does it, and one takes it back. | A price is a promise to customers, and a slip in one purchase must not reach the shelf. |
| Does it say what others charge? | No. Only the shop's own purchases count, and the warning names the one it comes from. | In August 2024 shops were closed for raising prices on goods they had bought before. Whoever is asked can open the purchase. |
| Whole kinds in one tap: is that not too easy? | Each price is shown as it is and as it will be, and how many of the goods did become dearer. It can be put back for a week. | When the birr falls, everything has to change on one morning. With paper that takes days. |
| Who sees it? | Whoever may see costs, and only those who may change prices are reminded on Home. | Whoever sells is not shown what goods cost. |
| What of a price somebody else just changed? | It stays as they made it, and is named. | The last tap must not win over a decision made a minute ago. |
| Can a purchase with a slip be corrected? | The cost of the goods can, from the warning. The purchase and what is owed stay as written. | The books are not rewritten afterwards. |

## The guide

| Question | Decision | Why |
| --- | --- | --- |
| Where is it? | On the web app at `/guide`, open to anybody, signed in or not. The phone app opens it in the browser, at the topic that is asked about: from the sign-in page, *Getting started*, *More → Help* and the short helps. The server hands out its address with the other links (`GET /app/about`), so it follows the live site. | One copy to correct: a clearer sentence reaches every shop the same day, without a new app. |
| And with no internet? | The same guide is a page to print and a PDF in each language (`scripts/guide/pdf.js`), to pass on in Telegram. | Selling works offline and must; reading how to seldom has to. A copy inside the app would stay wrong until the next version of it. |
| Which app does it describe? | The phone app, with what is different on a computer in a note at the end of each topic. | It is what most people in a shop hold. |
| Which language does it open in? | The one the app is in: the link carries `?lang=am`. A choice made on the page follows it into its address. | The browser it opens in is mostly set to English, whatever its owner reads. |
| How does it stay true? | `npm run check:guide`, in CI, reads it beside the app: every button it names must be a word the app has, and the Amharic one its translation; every picture must be there in both languages; and who may do what must be what the server's roles say. The pictures are taken from the real app by a script (`scripts/guide`). | A guide that names a button that is gone does more harm than none. |
| What is not in it? | The prices of plans, the accounts to pay into and the number for support, in words or in a picture. It says where the app shows them. | They are set in the console and change, and nobody should send money to an account they saw in an old picture. |

## Decisions made while building that the PRD did not raise

| Decision | Reasoning |
| --- | --- |
| Fonts are bundled in the mobile app, not fetched from a CDN | Without this the app renders **no text at all** when the font CDN is unreachable — precisely the situation it is built for. Amharic also needs Ethiopic glyphs a Latin-only default font does not carry. |
| Every product owns at least one variant, created implicitly | Stock, sales and pricing then have exactly one shape to handle, while the API still accepts a product with nothing but a name. The alternative — nullable variant references everywhere — invites exactly the kind of bug tenant isolation and stock accuracy cannot afford. |
| A row from another business returns 404, not 403 | A 403 confirms the id exists somewhere. |
| "Block" credit-limit behaviour cannot be overridden | Three behaviours exist — warn, require approval, block. If block were overridable it would just be "require approval" with a worse name. |
| "Require approval" needs an explicit, audited override | Holding `credit:limit_override` is not the same as having used it. The sale is refused until the caller sends `override_credit_limit`, and the override is written to the audit log with who approved it. Before this, anyone with the permission was waved through silently. |
| An invitation never replaces an existing password, and asks for it | A person invited to a second business already has an account. Accepting the invitation activates the membership and keeps their password; only an account that has never signed in takes its password from the invitation. Otherwise an invitation token would have been a way to reset someone's password. An account that has a password must also type it to accept: the inviter is shown the link, and anybody can invite any email or number, so the link alone would sign the inviter in as that person. For the same reason the link and the code are shown only to people who may manage the team, and a pending invitation shows what the inviter typed, not the account it matched. |
| Platform support access is read-only | The support token keeps only view and report permissions, is refused by every posting route and is pinned to one business. Support can see what the owner sees and change nothing, and the grant is in the business's own audit log. |
| Payables need `purchase:view` | A salesperson may record customer payments; supplier payables are purchasing data and stay out of reach even by id. |
| Document numbers come from a locked sequence | Counting rows to pick the next number let two concurrent sales pick the same one. A per-business, per-kind, per-year row read under `FOR UPDATE` serialises them, and it seeds itself from existing numbers so an upgraded database continues its numbering. |
| Rate limits live in process memory | Enough for the single-container deployment the PRD starts with, and honest about it: a multi-worker deployment needs the same limits at the proxy or a shared window, and the interface allows the swap. |
| A route's changes are committed before its answer is sent | FastAPI's default now runs the session's commit after the response, so a commit the database refused would still have been answered as a success: a till told a sale was saved that was not. The session dependency asks for the earlier step (`scope="function"`), and `test_db_session.py` holds it there. |
| A live server's first administrator is made on its command line | There is no sign-up for the console, and the demo data's administrator has a password written in this repository, so the demo refuses to load outside development. `python -m app.manage` creates, re-passwords and disables administrators, and each is audited; a new password ends the sessions opened with the old one, as it does for shop accounts. |
| A live server does not publish its API map | `/docs`, `/redoc` and the OpenAPI document are served in development only. Nothing outside needs them; `API_DOCS=true` turns them on for a while. |
| One domain, with Caddy in front | `/api` and `/health` go to the API and the rest to the web app: one certificate, which Caddy renews itself, and no cross-site requests to allow. Caddy replaces `X-Forwarded-For` with the caller's address, so one trusted hop gives rate limits the real one. |
| The phone app's id is `et.suqe.app` | Chosen before the first release, under the new name. An app's id cannot change once people use it: another id is another app. Moving to the release key already meant one reinstall on every test phone, so the id changed then, at no extra cost. The Kotlin code's package stays `et.estock.estock_mobile`; nobody sees it. |
| Daily digests are once per person per day | The worker runs hourly; low-stock digests and trial warnings check whether the person was already told today, in the business's day. |
| A manager can compare branches, but only their own | The report filters to branches the caller is assigned to, so cross-branch visibility is impossible without the assignment. |
| A till sells from a branch somebody chose, and only from one of theirs | Whoever is assigned to more than one open branch (an owner, a manager) sees "Selling from …" above the search — a bar on the phone, a list on the web — and the choice is kept on that phone or in that browser for that person only. The stock the till shows is that branch's shelf: the phone reads it from the branch picture, the web asks the product list and the barcode lookup for one `branch_id`, and a product counted but not on that shelf is 0 there rather than unknown. A salesperson of one branch is offered nothing and always sells from it. Every sale, queued ones too, says its branch, and the server refuses any branch the seller is not assigned to, for selling and for looking at a shelf. Without it the phone's sales took the main branch: the stock of the wrong shop went down, or the sale was refused. Closed branches are not offered. |
| A business must always keep one active owner | Demoting or disabling the last owner would lock everyone out. |
| An outstanding invitation holds a seat on the plan | Counting only active members would let a three-seat business invite thirty people and have them all walk in. Deactivating a branch, a product or a member frees its slot, which is how a business makes room without deleting history. |
| A new permission needs a backfill migration | `role_permissions` rows are written once per business at registration, from the bundle in force then. `sale:refund` would have been invisible to every business that already existed — including its owner — so the migration grants it to the owner and manager roles, matching what a business registering today gets. |
| A buyer is a separate customer record in each shop | `Customer` is tenant-scoped, so someone buying from three shops becomes three records. That is right for each shop's own books and credit limits. It does mean there is no unified buyer account across the platform; a marketplace-level buyer identity mapping to the per-shop records is the extension point if one is wanted. |
| A cross-shop request's status is derived, not stored | It depends on several shops' quotations, so a stored column would have to be rewritten whenever any one of them answered, and would read "open" forever the first time that was missed. Only `withdrawn_at` is stored, because no quotation implies it. The same reasoning as derived credit status. |
| Credit settlement is summed with a sign | A receivable is settled by money in, a payable by money out. A refund moving the other way has to reduce what is settled rather than add to it, so `recalculate` sums against the direction that settles that kind of balance. |
| The reminders Suqe sends by itself go to staff only | The PRD is explicit: a generated reminder is not proof anyone was contacted. Every reminder body says so. A message to a customer is sent by a person, from the shop's own phone; see [the customer's debt page](#the-customers-debt-page). |
| Money stored at two decimals, quantities at three | ETB has two decimals; three on quantity supports goods sold by weight or volume. Inputs are rounded on write, so the value held in memory is the value stored. |
| A storefront order is a proforma request the seller confirms | The basket is priced from the catalogue so the seller reviews rather than retypes, but no price reaches the customer as a quotation until a person sends it. PRD 14 asks for review by an authorised person, and a shop that hides prices online would otherwise be quoting blind. |
| A visitor's request is matched to a customer by phone number | It is the one identifier a walk-in customer reliably has, and the contacts screens already store numbers in one canonical form. A second request from the same number lands on the same record instead of creating a duplicate. |
| The customer's link is issued at request time | One link shows the request, then the priced proforma, then the outcome, so the customer has one thing to keep and the seller has nothing to send twice. |
| Product photos are public assets by unguessable id | The storefront serves them without a token; only assets flagged public are ever served that way, and a new upload gets a new id so caches never go stale. |
| Sale numbers restart per business and per year | `S-2026-000001`. A business should not be able to infer platform volume from its own numbering. |
| An account can be a phone number alone; email is optional | Many people who work in a shop have a phone and no email. Sign-up, sign-in and invitations take a phone number, stored once in `+251…` form and unique per account; an email still works for those who have one. |
| Joining and password resets use a six-digit code the owner hands over | There is no SMS provider, so nothing can be texted. The owner gets the code on screen and gives it in person or reads it out. A code to join lasts 7 days, one to reset a password 1 day; five wrong tries void it, and the reply never says whether a number has an account. A code is never given for an owner, for oneself, or for somebody who also works in another business — a code from one shop must not open an account used in another. |
| An owner with no email gets back in through Suqe support | Nobody inside a business may reset an owner. Support checks who is calling, then gives a one-day code from the operator console; the reason is kept in the business's audit log. |
| The server answers in Amharic when asked with `Accept-Language: am` | The phone app sends its language with every request, so refusals and notifications read in the language of the screen. Messages are written in English in the code and looked up in one catalogue; anything missing stays English rather than blank, and a test fails when a message the phone can meet has no Amharic. The website sends the language on its screen, so a browser set to one language does not get the server's messages in the other. The public shop, the marketplace and a customer's proforma link say their own sentences — the next step, the small print, the thanks — through the same catalogue. |
| Passwords stay at least 8 characters | Kept as it was while phone accounts arrived; a shorter PIN is a separate decision. |
| In Amharic the phone shows the Ethiopian calendar and clock | Most people count dates as ህዳር 22, 2019 and time from dawn (ጠዋት 3:56 for 09:56); a credit due date read in the wrong calendar costs money. It is a choice under More, shown with today's date in each calendar; English stays Gregorian unless chosen. The server keeps ISO dates; only the phone converts, so a date in a server sentence is converted on the phone too. |
| A due-date choice shows the day it lands on | "In 7 days · ህዳር 30" — a count of days is easy to misjudge, the day itself is not. |
| Reports' "this month" and "this year" follow the phone's calendar | In the Ethiopian calendar this month starts on the 1st of the Ethiopian month, so the phone asks for those days rather than the Gregorian month. |
| The owner's jobs are on the phone, in Amharic | Reports, staff, branches, the price rule, shop details and the subscription each have a screen under More, shown only to roles that may use them. Letting stock go below zero stays on the web: it is rare, and costly when switched on by mistake. |
| Amharic sentences are at most twelve words, and say what to do | Tests in the phone and the server fail on a longer sentence, or on one that explains the server, the ledger or the audit trail instead of the next step. |
| The everyday Amharic word where a formal one exists | ሊንክ, not ማስፈንጠሪያ; ዓይነት, not ምድብ; ቁጥር, not ማጣቀሻ. The same tests that keep sentences short fail on the formal words. |
| Small text is 15% bigger in Amharic | The marks that tell one Ethiopic letter from another are lost at caption size on a cheap phone. Only text under 14 px grows, so layouts hold; a test lays out every tab on a 360-pixel phone in Amharic and fails on any overflow. |
| A product may have a second name, in the other language | `local_name` beside `name`: every search — the till, stock lists, the online shop, the marketplace — matches either, so ጤፍ finds "Teff flour". The phone leads with whichever name is in the screen's script, so it does not matter which box a shop typed it in. Spreadsheet imports take an "Amharic name" column. |
| Hard ideas get two or three short sentences of help, where they appear | Credit limits, write-offs, proof of payment and prices sent to a customer each have a "What is this?" sheet. Rarely used fields stay behind "More details". |
| A new shop starts with eight product categories and a walk-in customer | In the language it signed up in (ምግብና እህል, መጠጦች… or Food and grains, Drinks…), so the first product has somewhere to go and the customer list is not empty. Categories are a start, not a rule: they can be renamed, removed (their products stay, uncategorised — but not while the category has its own price rule) or added to, on the phone and the web. No "Other": a product in no category already is that. Shops that existed before are left as they are. |
| The walk-in customer is who a sale goes to when nobody is chosen | So its page shows the sales nobody else was named on, rather than being an example that never fills. It can never buy on credit — nobody could be asked to pay — and the server refuses that, in Amharic too. Marked by `customers.is_walk_in`, so a shop can rename it. A shop without one sells to nobody, as before. |
| After sign-up the phone welcomes the shop once, then Home shows the next step | The welcome says what the shop was given. The getting-started card shows one step at a time, with one plain sentence on why it matters and a button to do it: goods, customers, a first sale, workers, the shop's phone and address. Steps tick from what the server says is done — the walk-in customer does not count as a customer — and from what the phone already knows, so a product just added ticks at once. Workers and shop details can be put aside ("I work alone"); the card can be hidden and found again under More. Nothing is shown until the server has answered, so an old shop that is offline is never told to make its first sale. The web's checklist gained the customers step and a reason under each step. |
| A sale says who made it | The sales list names the worker on sales somebody else made, so an owner sees who sold what — what adding workers promises; your own sales carry no name. The receipt always says who sold it, as a paper one would. A sale to the walk-in customer is listed by what was sold, since every such row would otherwise read the same. |
| The phone prepares proformas, not only answers requests | Most proformas start with a customer asking in person or on the phone, not through the online shop. "New proforma" on the Shop tab, for whoever may manage proformas, asks only who it is for — never the walk-in customer — and what they want; prices come from the catalogue. It is saved as a draft and opens on the proforma screen, where prices are checked, it is sent, and its link shared. |
| The app is called ሱቄ (Suqe) | "My shop": what it is, in the words its users speak, where "Estock" read as an inventory tool, or a share-trading one, and meant nothing in Amharic. Amharic screens say ሱቄ, English ones Suqe, and Android's name under the icon follows the phone's language. Names nobody sees keep "estock" — the Dart package, class names, the database, the iOS bundle and Android app ids, saved keys on phones and browsers, the Windows firewall rule and the shell-profile marker — so builds, upgrades, sign-ins and set-ups carry on as they were. |
| On a computer every section is in a sidebar | The PRD's short bar ending in More is for a phone and a tablet, and they keep it. A computer has room for the lot, and More would only list what the sidebar already shows — Credit, Customers & suppliers, Notifications, Settings — with New sale above them all. The sidebar starts at 1180 px: below that, beside it, the sales, products and credit lists fold into cards. From 1280 px the till puts the search beside the cart. |
| The web app brings its own Amharic letters | Noto Sans Ethiopic, cut down to the Ethiopic letters (about 95 KB a weight), so ሱቄ and Amharic product names look the same on every computer instead of in whatever the system has, or as boxes. A page with no Amharic on it never downloads them. |
| The web speaks Amharic, as the phone does | Every page a shop or its customers read: signing in, the shop's own screens, the public shop, the marketplace and a customer's proforma link. The English in the code is the key (`tr("Sign in")` is ይግቡ), with the phone's words wherever the two say the same thing. The choice is kept in a cookie, so the server draws even the first page in it, and in the browser; a first visit follows the browser's own language. The switch is in the corner before signing in, at the foot of the sidebar, under More, and beside the basket in the public shop. A shop that signs up in Amharic gets its starter categories in Amharic. |
| The operator console stays in English | It is read by the platform's own staff. Its few shared pieces — a pager, a badge — follow the language, but its pages do not. |
| In Amharic the web counts in the Ethiopian calendar | Dates and times read ህዳር 29, 2019 and ጠዋት 3:56, as on the phone. The browser's date boxes stay Gregorian — they are the browser's own — so the Ethiopian day is written under each one once a day is picked. |
| The web's Amharic is checked as the phone's is | `npm run check:amharic`, part of `make lint-web` and CI, fails on English with no Amharic, a placeholder lost, a sentence over twelve words, a formal word, or `tr()` at the top of a module, where it would be worked out before a language is chosen. |

## Deliberately not built

Listed here so the boundary is explicit rather than an oversight. See
[roadmap.md](roadmap.md).

- **Purchase orders and customer-specific pricing** (PRD V1.5). A purchase is
  recorded when the goods arrive; there is no order sent ahead of it.
- **Offline receiving, transfers and stock counts.** Offline *sales* are built;
  the rest each need their own conflict answer.
- **Payment gateway integration.** Local methods are recorded, not processed —
  the PRD asks for exactly this in MVP.
- **Text messages to a shop's customers from our server.** SMS is used for one
  thing, the codes that prove a phone number. A reminder of a debt goes from
  the shop's own phone.
- **PDF rendering of proformas and receipts.** Both pages are print-to-PDF
  ready; a server-side renderer was not added.
- **Reserving stock for an accepted proforma.** PRD 13 forbids a request
  reserving stock until a defined fulfilment step exists. Acceptance is
  recorded and the seller is told; stock moves when they convert the proforma
  as the goods go out.
- **Packs on proformas, the online shop and the marketplace, and stock counts
  in packs.** These still count in the product's own unit; the till, deliveries,
  returns and reports are where packs were needed first.
- **A delivery charge on a converted proforma.** A sale has no delivery line,
  so conversion carries the goods only and returns a warning naming the charge
  to record separately. Modelling delivery on sales is a decision for the
  business, not something to invent.
