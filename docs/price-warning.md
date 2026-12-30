# The price warning

A shop buys cement at 2,050 and sells it for 2,150. One morning it costs 2,180. The
price on the shelf is the same as yesterday, and every quintal that is sold now
leaves the shop 30 birr short when it buys the next one. Nobody sees it happen: the
till is full, and the money does not reach for the same goods again.

Saving a purchase is the moment when it can be seen. So as soon as something was
bought at a dearer price, Suqe shows it:

> **Cement PPC**
> You sell it for **2,150**. It cost you **2,180** · today · P-2026-000014
> When you buy it again, you are 30 birr short on each.
> **[ Change to 2,300 ]**  Another price · Leave it

One tap changes the price, and one tap takes it back.

## What is too cheap

Each price is held against **what one cost the last time it was bought**, its share of
the transport included. Not against the average of all that is on the shelf: the
average says what was earned, and the last cost says what the next one will take.

| | Told when |
| --- | --- |
| **It earns nothing, or loses** | The price is the last cost, or below it. Always. |
| **It earns much less than it did** | The dearer cost has eaten a quarter or more of what the shop used to earn on one. |

A quarter of the *profit*, and not so many percent of the cost. Cement that goes from
2,050 to 2,100 is only 2% dearer, and half of the 100 birr is gone. A phone cover that
goes from 100 to 110 and sells for 200 has lost a tenth, and nobody needs to hear it.

"What it used to earn" is measured from the cost at which the price was last set. So
ten small steps up are seen as well as one big one.

A pack with a price of its own, a carton for 1,100, is looked at by itself. One
without sells for its pieces' price, and follows it.

Left out are goods without a price or a cost, goods taken off the list, and goods that
are sold out and were not bought in the last 30 days.

## What is proposed

Enough to earn the same share again. Cement that sold for 2,150 when it cost 2,050
earned 4.9%. At 2,180 that is 2,286.

The number is then made one that this shop would write: **as round as its price is
now**. 2,150 is a price in fifties, so it becomes 2,300. 43 becomes 46, and 12.50
becomes 14.50. Rounding never moves a price by more than it is raised, nor by more than
a twentieth: 1,000 that only has to rise by 6 becomes 1,005, and not 1,050. If the shop
has set *Round prices to* in its price rule, and the price now keeps to it, the new one
does too. What is proposed is always above the cost, and above the price now.

When it is not known what an item used to earn, because it was sold below its cost all
along, the share comes from the first of these there is:

1. the shop's price rule,
2. what the other goods of its kind usually earn, or all goods, if there are three or more,
3. nothing: the next round number above the cost.

## Correcting a slip

A cost that has doubled is more often a slip of the finger than a price. Then
Suqe asks to look at the cost first, and leaves the item out of *Change them all*.

*Correct the cost* asks for one number, the one on the card: for one, or for a whole
carton, with its share of the transport. The goods and all their packs take it, and the
answer says whether the price was fine after all.

The purchase stays as it was written, and so does what is owed to the supplier: no
purchase is ever changed after it was saved. The card says so.

## Leaving it

*Leave it* is for goods that are meant to be cheap. Nothing more is said of them until
they cost more again: at least 2% more, if they were already sold below their cost.

## Raising many at once

**Change them all** does what is proposed for everything on the list, after showing
each price as it is and as it will be.

**Raise a whole kind** takes a kind of goods, or all goods, and a percentage. It shows
every price as it is and as it will be. Anything can be left out or given another
number, and one tap does it. The percentage it starts with is how much dearer that kind
of goods has become in the shop's own purchases.

A percentage too small to change a price leaves it: 3% of a 2 birr sweet is nothing.

**It can be taken back.** The last raises are listed, and *Put the old prices back*
undoes one: every price that has not been changed again since.

A price that somebody else changed while the list was open is not overwritten. It is
said which one it was, and it stays as they made it.

## What it does not do

It never changes a price by itself, and it never says that goods should cost more
because others charge more. What it goes by is in the shop's own books, and every
warning names the purchase it comes from.

That matters here. In August 2024, days after the birr was let go, the ministry of trade
said it had closed more than 2,000 shops for "unjustified price hikes and hoarding"
([Reuters](https://www.investing.com/news/economy-news/ethiopia-imports-cooking-oil-after-currency-float-3555242)).
In Addis Ababa the city's trade office said of the shops it had closed that their goods
"were imported before the new exchange rate"
([Reuters](https://www.investing.com/news/economy-news/ethiopian-local-authorities-crack-down-on-price-hikes-after-currency-float-3549343)).
A shop that raises a price after it bought dearer has the purchase to show for it. When
a whole kind is raised, Suqe says how many of the goods in it did become dearer.

Prices that others really paid, without names, need many shops. They are for later.

## Who

| | Needs |
| --- | --- |
| See what is too cheap | `cost:view` and `product:view`: owner, manager |
| Change prices, take a raise back, leave an item | `product:manage`: owner, manager |

Whoever sells sees no costs, and so none of this. Support staff who look into a shop can
read and change nothing, as everywhere.

## Where it is said

- **After a purchase is saved**, on the phone and on the website: at once, the goods of
  that purchase.
- **While a purchase is typed**: a line in red when the cost is above the price.
- **Home**: one line while something waits.
- **More → Prices to look at**, and on the website under *Products*.
- **In the evening's answer** ([evening-message.md](evening-message.md)): goods that
  were bought since the last message and are still sold below what they cost.

## Where it lives

| | |
| --- | --- |
| `services/price_warning.py` | What is too cheap, what is proposed, raising, taking back, leaving. The numbers above are at its top. |
| `models/catalogue.py` | `priced_at_cost` and `price_kept_at_cost` on `product_variants` and `product_packs`; `price_raises` and `price_raise_lines`. |
| `api/v1/routers/prices.py` | `/prices`, what the two apps ask. |
| `mobile/lib/screens/prices_screen.dart`, `raise_prices_screen.dart`, `mobile/lib/widgets/price_card.dart` | The phone's screens. |
| `web/src/app/products/prices/`, `web/src/components/PriceWarning.tsx`, `web/src/lib/prices.ts` | The website's pages. |

`priced_at_cost` is written wherever a price changes, by the same hook that keeps the
price before it (`PriceChange`). So a price that is changed in the product's form, by a
spreadsheet or by the price rule counts as set, too.

Every phone that sells has its own copy of the prices, and takes the new ones the next
time it is opened or refreshed. A sale it makes until then at the old price is accepted
as the shop's own price of that hour, and not as a discount.
