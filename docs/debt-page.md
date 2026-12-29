# The customer's debt page (ዱቤ)

Most shops write ዱቤ in a notebook, and only the shop can read it. The customer
forgets how much is left, the shop is shy to ask, and a payment by telebirr
that nobody crossed out is asked for twice.

With this, each customer who buys on credit has a page of their own: what they
took, what they paid, what is left, the day to pay and where to send the money.
The shop sends them its link in a short, polite message, from its own phone.
When the money comes in by telebirr or the bank, the debt goes down by itself.

Suqe itself writes to nobody. The app puts the message together, and somebody
in the shop taps **Send**.

## Bringing in the notebook

**Receivables → Write an old debt**, or the same on the customer's own page:
who, how much, and what for if you like. The day they took it can be up to ten
years back. No stock moves and nothing is added to the day's sales.

Whoever wrote one may take it back within an hour, while nothing is paid on
it. After that only the owner can cancel it, as with any debt.

## Sending a reminder

**Customers → the customer → Send a reminder.** The app shows the message as
the customer will read it, in Amharic or English, with the link under it. Then:

- **SMS** opens the phone's own messages app with the words and the number in
  place. It costs what two or three SMS cost on that phone: the link, and
  Amharic letters, make it that long.
- **Telegram** opens the chat with them, with the words in place.
- **Copy** is for anything else.

The app then writes down that a message went out today, so two people in the
shop do not remind the same customer twice. **It was not sent** takes that
back.

The last words, "Please pay when you can. Thank you.", are the shop's to change
under **Change the words**. The sum, the day and the link cannot be changed
there: they are what the books say.

The same page is offered at two better moments than a reminder: after a sale on
credit ("you took goods for 2,800 birr from Abeba today") and after a payment
("your 5,000 birr has reached Abeba. Thank you.").

## What the customer sees

The page opens in any browser, without an app or a password, in the language of
the message.

- What is left, and the day to pay.
- Where to send the money, with a button that copies each number.
- **I have paid**, for telebirr or a bank transfer: the payment number and how
  much it was.
- Everything they took and paid since they last owed nothing, newest first.
  Older things are one tap away. The lines always add up to what is left.
- A button to call the shop, its Telegram, and its online shop.
- At the foot, one line for a customer who has a shop of their own: how to try
  Suqe.

It shows nothing else of the shop: no cost, no other customer, and no note that
staff wrote about them.

**The link is the key.** Whoever has it can open the page, so send it only to
the customer. **Close this link**, on the customer in both apps, shuts the page
at once, and the next message carries a new link. A shop that is suspended or
being deleted has its pages closed too.

The app shows when the customer last opened it. The shop's own look, by **See
their page**, does not count.

## Where customers pay

**More → Where customers pay**, for the owner alone: up to six accounts, each
with its bank, number and the name on it. They are on every customer's page.
Every change is written in the shop's history with the old and the new number,
because whoever changes this number moves the customers' money.

Without an account there, the page still has the shop's number to call, and says
nothing of where to pay.

## When they pay

**In the shop.** *Take a payment* on the customer's page takes one sum for
everything they owe: the debt that falls due first is paid first. More than they
owe is refused. A payment can be undone.

**By telebirr or the bank, with a phone that reads the messages.** See
[payment-check.md](payment-check.md). Money that no sale claimed goes to what
its sender owes, when it can only be one customer:

| It is taken off by itself when | |
| --- | --- |
| The same person paid for this customer before | and for no other customer |
| or the phone number ends the same | and one word of the name agrees, or the amount is exactly what they owe |
| or two words of the name agree | and the amount is exactly what they owe |

"Exactly what they owe" is all of it, or one whole debt.

It is never done when two customers fit, when the money is more than they owe,
or when somebody else's sale of the same amount within the hour has not seen its
money. It waits 15 minutes for the till, and 75 when the amount is not exact.
The owner and managers are told each time, and can undo it. Money taken off a
debt again closes none by itself after that.

The rest waits in the evening's list, **End of day → Money that came in**. Tap
it: under **Or was it for a debt? Whose?** the likeliest customer is first, with
why. From then on the app knows that sender.

**"I have paid."** What the customer types is only what they say. If the money
with that number is here already, or once it comes, the debt goes down at once.
Without a phone that reads, somebody looks in the account and taps **It came**
or **It did not come**, on the customer's page or at the top of Receivables. A
number this shop has taken before is refused, without a word on whose it was.
A customer can have three waiting at a time, and give ten in a day.

## Who may do what

| | Owner | Manager | Salesperson | Stock keeper |
| --- | --- | --- | --- | --- |
| Send the link, close it, say it was sent | ✓ | ✓ | ✓ | |
| Write an old debt | ✓ | ✓ | ✓ | |
| Take a payment, say if a payment came | ✓ | ✓ | ✓ | |
| Say in the evening whose money it was | ✓ | ✓ | | |
| Keep other words for the reminder | ✓ | | | |
| Say where customers pay | ✓ | | | |

These come from permissions (`credit:view` with `credit:followup`,
`credit:create`, `credit:payment`, `report:sales`, `settings:manage`), so a
shop's own roles follow them.

## What is kept, and for how long

- When the page was last opened. Nothing of the phone or the place it was
  opened from.
- What the customer types under *I have paid*, with the customer's record.
- That a message was sent: by whom, when and in which language. Not whether it
  arrived; the app cannot know.

All of it goes with the shop when the shop is deleted. The page tells browsers
and search engines not to keep it. The privacy policy says the same
(`web/src/lib/legal.ts`). Change both together.

## What it cannot do

- **It cannot send by itself.** A reminder goes when somebody sends it. An SMS
  from our server would come from a number the customer does not know, and
  would cost the shop money for each.
- **It cannot know that a message arrived.** It knows only that somebody said
  they sent it, and that the page was opened.
- **It can be wrong about who paid**, when a brother pays from his own phone
  and has the same name as another customer. That is why the owner is told.
- **Telegram opens the right chat only** when the customer let people find them
  by phone number, which most have not changed, or when their Telegram name is
  written on their record.
- **With no domain, the link has bare numbers in it** and looks like something
  not to tap. Get a domain before sending many
  ([deploy.md](deploy.md#giving-it-its-own-domain-later)). Links already sent go
  on working: the installer keeps the old address.
- **No reminder to the shop to send reminders.** The credit list has *Overdue*
  and *Due soon*, and staff are told of each day to pay as before.

## Where it is

| | |
| --- | --- |
| The page, the link, the message, the accounts | `backend/app/services/debt_page.py` |
| Whose money it is, and *I have paid* | `backend/app/services/debt_closing.py` |
| Comparing names, in Amharic and Latin letters | `backend/app/core/names.py` |
| One payment for several debts, old debts | `backend/app/services/credit.py` |
| The customer's page | `web/src/app/d/[token]` |
| The shop's side on the web | `web/src/components/CustomerDebt.tsx`, `PaymentForm.tsx`, `PayTo.tsx` |
| The shop's side on the phone | `mobile/lib/widgets/write_to_customer.dart`, `take_payment.dart`, `payment_claims.dart`, `screens/old_debt_screen.dart`, `screens/pay_to_screen.dart` |
| Opening the phone's messages app | `MainActivity.kt`, channel `suqe/text_message` |
| Tests | `backend/tests/test_debt_page.py`, `test_debts_paid.py`, `mobile/test/debt_page_test.dart` |

The words of the message are in `debt_page.py` (`SAID`, `OUR_WORDS`), in both
languages, with the name, the sum and the day put in whole. Amharic changes the
end of a word by its place in the sentence, so a new sentence is written, not
put together.

The app that every shop has asks for no permission to send: it only opens the
messages app, and the person taps Send there. GitHub tries it on every change to
the app, on Android 9 and Android 15: a reminder is asked for, and the phone's
own messages app must open with the words and the link in it
(`.github/scripts/owners-app.py`).
