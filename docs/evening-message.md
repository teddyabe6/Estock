# The evening message

An owner who is not in the shop cannot see a drawer that is short, a transfer
that never came, goods that are gone from the shelf, or a sale somebody
cancelled. The books know, but nobody opens six screens at eight in the evening.

So every evening Suqe puts the day into one answer, **all is good** or **where
to look**, and sends it to the owner on Telegram:

> ⚠️ **Look at 4 things. Sold today: 17,490 birr.**
> Abeba Wholesale & Retail · Tuesday, 29 December
>
> 1\. Merkato main branch: the drawer is 100 birr short. Counted 9,840, and
> 9,940 should be there.
> 2\. The money of 1 sale did not come in: 640 birr.
> 3\. 1,500 birr came in without a sale.
> 4\. Merkato main branch · Rice 5kg: 2 missing, worth 1,500 birr. Counted 14,
> and 16 should be there.
>
> ✔️ The money of 2 payments came in: 5,650 birr.
> – Bole branch: the drawer was not counted.
>
> 11 sales: cash 11,200 · Telebirr 5,390 · bank transfer 900 …

The same answer is in both apps, for today and any day before it: **More →
Evening message**. It needs no Telegram there. Telegram starts once a bot sends
it, which whoever runs the server turns on with one line
([deploy.md](deploy.md#the-evening-message-on-telegram)). Until then both apps
say so there, and an update of the server names that line at its end.

## What it looks at

| | Look at it | It is right | Not checked |
| --- | --- | --- | --- |
| **Drawers** | Counted, and short or over. Or not counted, when it mostly is by that hour. | Counted, and right | Not counted, and mostly is not, or later |
| **Money by telebirr and the bank** | A sale whose money did not come. Money that came without a sale. The phone that reads the bank's messages is silent. | The money came in | Nobody looked: no such phone, or the number was not asked for |
| **Five items on the shelf** ([five-items.md](five-items.md)) | Goods missing, or more than there should be. Goods left out. Not begun, when it mostly is by that hour. | Counted, and right | Not begun, and it is only now and then |
| **Cancelled sales** | Any that somebody else cancelled that day | | |
| **Goods taken off by hand** | Any that somebody else took off that day, on balance | | |
| **Prices** ([price-warning.md](price-warning.md)) | Goods bought that day that still sell for less than they cost | | |

The first line is the answer:

- **Look at 4 things.** Something is in the first column.
- **All is good.** Nothing is, and everything there was to check was checked.
- **What was checked is right.** Nothing is, and something was not checked.
- With nothing checked at all it only says what was sold. It never says "good" of
  what nobody looked at.

What the reader did themself is left out: they know about it. The figures come
from where the screens take them (`services/reports`, `cash`, `payment_check`),
so the message and the app cannot disagree.

A drawer is "mostly counted by then" by the middle of its last nine counts, of
the last 30 days. A shop that counts at nine is not told at eight that it forgot.
The five items are looked for the same way, once they are counted on most days.

After that come the day's figures: sales by way of paying, debts paid back, what
was paid out, goods brought back and each branch. For today there is also what is
running out, of the goods sold that day, and who waits for the reader: online
orders, and customers who say they have paid.

## Looking into it

Each line opens what is behind it: the day's count, the five items, the money
that came in, the day's cancelled sales with who, when and why, what was changed
by hand with the same, or the prices to look at. In Telegram, **Look in Suqe**
under the message opens that day's answer on the website. It is there only when
the site has an `https://` address: Telegram opens no other.

## Connecting Telegram

**More → Evening message → Connect Telegram**, by whoever may see the shop's
sales: owners and managers. Each connects their own.

- On a phone with Telegram, **Open Telegram** opens the chat with the bot.
- For Telegram on another phone there is a square for its camera, and a number to
  send to the bot.
- In the chat they press **START**. The first answer comes at once.

The number works for 15 minutes, and once. Telegram tells the bot nothing else
that says who somebody is, so the app tells the person, and the owners, whose
Telegram it now goes to. After five wrong numbers from one chat, it waits an hour.
In a group the bot refuses, and the number written there works no more.

One person may read for several shops in the same chat.

## When it comes

- At **20:00** by the shop's clock (ማታ 2:00). Each reader may choose another half
  hour from 17:00 to 23:00, and Amharic or English.
- **Asked at any time**, by the key *How is today going?* or by writing anything,
  the bot says how it is so far.
- **A drawer or the five items counted later** are told once, by themselves, two
  minutes after the count.
- **What happened after the message** (more sales, a cancelled sale, a drawer or
  items never counted) is in the next one: "After yesterday's message, …".
- **Nothing at all for three evenings**, and it rests until something is sold.
- **More than two hours late**, it comes without a sound.
- **The shop's plan ran out:** the reader is told once, and it comes again when it
  is paid.

`/stop` ends it, and so does the switch in the app or blocking the bot. `/start`
or the switch brings it back.

## Who may read it

The right to see the sales (`report:sales`) is asked for before every message. A
manager of one branch reads of that branch only. The owner sees who else gets it
under **Who else gets it**, and can stop them. Whoever leaves the shop, is
stopped by the owner or gets other work there is forgotten in that moment.

## What leaves Suqe, and what is kept

Telegram carries it, a company outside Ethiopia, and the chat keeps it. So the
message holds the names of the shop and its branches, sums, and names of goods,
and **never the name of a customer or of anybody who works there**. What goods
cost the shop is not in it either.

Of the reader Suqe keeps the chat's number, the name they use on Telegram, the
hour, the language, and which day they were last told about. What they write to
the bot is not kept. When they disconnect, all of it is deleted, with the notice
in the app that named their Telegram.

The bot's key is in the server's `.env` and nowhere else. The console shows, under
*Settings*, whether the bot works and how many get the message, and never who.

**Telegram does not always open in Ethiopia.** The server is elsewhere and goes on
sending; the messages wait in the chat. Whoever cannot open Telegram reads the
same answer in the app.

## How it works

| | |
| --- | --- |
| `services/day_answer.py` | The answer: what is looked at, and the words in both languages. |
| `services/evening_message.py` | Who gets it, connecting a chat, when it is due, and sending. |
| `services/telegram_bot.py` | What people write to the bot, and what it answers. |
| `services/telegram.py` | Talking to Telegram. |
| `api/v1/routers/evening_message.py` | What the two apps ask. |

The **worker** does all the talking to Telegram (`app/workers/scheduler.py`). It
asks Telegram for what people wrote, over and over, so nothing has to reach the
server from outside. Only one may ask for a bot at a time: do not run two workers
with one key.

It looks every 20 seconds whether a message is due. One that Telegram did not
take is tried again after 2 minutes, then 4, and so on up to an hour. When
Telegram says to wait, it waits that long.

Two tables: `telegram_bots`, what is known of the bot, and `evening_readers`, one
row for each person in each shop.

## Trying it without Telegram

`scripts/pretend-telegram.py` plays Telegram on your own computer, with the chat
as a page in the browser. How to start it is at the top of the file. The guide's
pictures are taken with it.
