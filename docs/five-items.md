# Five items a day

The drawer is counted every evening, and the shelf once a year. So when goods go
missing, nobody can say on which day, or who was there. Counting the whole shop
takes a day. Counting five items takes two minutes.

**More → Count five items**, on the phone and on the website:

1. Somebody taps **Begin**, and only then does Suqe pick five items.
2. They go to the shelf, count, and type how many are there.
3. A number that does not fit is asked for once more, without a word about how far
   off it is.
4. After the second number Suqe says it: *2 missing · worth 360 birr. Counted 16
   against 18.*

What it came to is part of the day's answer, which can come on Telegram every
evening ([evening-message.md](evening-message.md)):

> ⚠️ **Look at 1 thing. Sold today: 13,750 birr.**
>
> 1\. Socket 16 A: 2 missing, worth 360 birr. Counted 16, and 18 should be there.
>
> ✔️ The drawer is right.
> ✔️ 4 of the 5 items are right.

It protects whoever works there as much as the owner: a shelf that is right is
said to be right, every day.

## Which five

One count a day for each branch. Once picked they stay the same until the next
day: nobody can begin again for easier ones.

First come goods that did not fit at their last count, at most three, and then one
that the books have less than nothing of. The rest are drawn by chance, and some
come up more easily:

| | |
| --- | --- |
| Sold in the last 30 days | 3 times as easily |
| Among the dearest third of the shop | 2 times |
| Never counted this way | 2 times |
| Counted in the last 14 days | a fifth |
| More than 20 to count, or more than 50 | about half, or a quarter |

Left out are goods whose stock is not kept, goods the books have none of, goods sold
by weight or measure (24.300 kg never fits to the gram), and goods with more than 100
to count. 5 cartons and 3 loose ones are 8 to count, not 123: the app asks for
cartons and loose ones each in a box.

Goods that were wrong twice by the same number, and that nobody put right, are not
asked for again every day. Asking daily helps nobody.

## Counted blind

Whoever counts is not told what the books say, and the server does not send it: not
before the first number, and after it only that it does not fit. Nor in which
direction. Otherwise the easy answer is the number that is expected.

An owner or manager who looks on, and has counted none of it, sees everything.

After it was told, it can still be counted again: a sale is written down late, or two
more stand behind the door. A number that fits only since the app had said how many
there should be, though nothing was sold or bought in between, is marked. The owner
reads *9 at first, then 10 once the app had said the number*.

**What it cannot do:** whoever may see the stock list can look the number up there.
So the guide tells the owner to count the five themself now and then.

## What the books had at that moment

The count is held against the books as they were when it was typed. So selling goes on
while somebody counts.

A phone that sells without a connection tells the server later. A sale made before
the count that comes in after it explains what seemed to be missing, and the page says
so. The phone also sends its own waiting sales before it sends a count.

## Putting the stock right

**A count changes no stock.** Somebody who may correct it (`stock:adjust`: owner,
manager, stock keeper) can tap **Put the stock right**. The difference becomes one
movement, a *count adjustment* with the note "Counted 16, and the books said 18".

It can be done when the goods were counted twice and nobody has corrected their stock
by hand since. After it, that count is closed. The evening's answer still says that
they were missing: otherwise the way to hide a loss would be to put it right.

## Who

| | Needs |
| --- | --- |
| Count, and write why something is missing | `stock:view`, and `stock:count` or `sale:create`: everybody who sells or keeps stock |
| Put the stock right | `stock:adjust` |
| See the counts of other days, and who made them | `stock:view`, and `report:sales` or `stock:adjust` |

All of it only for the branches somebody works in. Support staff who look into a shop
can read and change nothing, as everywhere.

## In the evening's answer

| | Look at it | It is right | Not checked |
| --- | --- | --- | --- |
| **Five items** | Goods missing, or more than there should be. Goods left out of the count. Not begun, when it mostly is by that hour. | Counted, and right | Not begun, and it is only now and then |

While somebody is still counting it says only that they are, and nothing of what they
found: a first number that does not fit is often only a sale rung up in that minute. The
count *rests* when all five are counted, or 15 minutes after the last number.

"Mostly" is on 4 of the last 7 days, by the usual hour. A shop that never uses it
never hears of it, nor does a branch that sold nothing that day.

A count that comes after the evening's message is told once by itself, two minutes
after it rests, in one message with a drawer that was counted late. It comes without a
sound when all is right, and not to whoever made the count.

**No message names a worker.** Who counted stands in the app, for whoever may see it.

## Where it is

| | |
| --- | --- |
| `services/spot_check.py` | Picking, counting, reading a count against the books, putting right. The numbers above are at its top. |
| `models/spot_check.py` | `spot_checks`, one for a branch and a day, and `spot_check_items`, its goods. |
| `api/v1/routers/spot_check.py` | `/stock/spot-check`, what the two apps ask. |
| `services/day_answer.py` | What the evening says of it. |
| `mobile/lib/screens/five_items_screen.dart` | The phone's screen, and its line on *End of day*. |
| `web/src/app/stock/five/`, `web/src/components/FiveItems.tsx` | The website's page, and its lines on *Home* and *End of day*. |

A count is never deleted. Two people who count the same item at once cannot overwrite
each other: each number is sent with how many tries its phone had seen, and the second
is told to look again. The same number sent twice, by a phone that lost its connection,
counts once.

*Home* reminds whoever has counted at that branch in the last 14 days, and nobody else:
from five in the afternoon, or at any hour while the day's count is begun and not
finished.
