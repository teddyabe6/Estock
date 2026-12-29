# Payment check

A customer pays by telebirr or a bank transfer, straight into the shop owner's
account. The bank tells the owner's phone. Whoever is at the till sees only
what the customer holds up, and that can be made up, or be yesterday's.

With the payment check, the owner's phone passes on what the bank's message
says. The till waits for it, shows how much came in and from whom, says it
aloud, and saves the sale. In the evening the owner sees money without a sale,
and sales without money.

It is off until an owner turns it on. Nobody is ever stopped from selling: a
message can be late, or a phone without power.

## Two apps, and why

| | `/suqe.apk` | `/suqe-owner.apk` |
| --- | --- | --- |
| For | Every phone in the shop | The one phone that gets the bank's messages |
| Asks Android for SMS | Never | Yes, when the owner turns it on |
| Waits for the money at the till, and speaks | Yes | Yes |

Google's Play Protect stops an app that comes from a website and asks to read
messages. Were every shop's app to ask, no shop could install it. So the app
that reads messages is a second one, and only the owner needs it.

They are the same app, with the same id and the same key, built from the same
code; the owner's has one more part in it, `mobile/android/bank_messages`.
Android takes the one for an update of the other: everything on the phone
stays, and its owner stays signed in. The build on GitHub fails when the usual
app asks for messages.

An iPhone lets no app read messages. A shop with only iPhones uses the
[payment number](#with-no-phone-that-reads) instead.

## Turning it on

On the Android phone that gets the bank's messages, signed in as the owner:

1. **More → Payment check → Get the owner's app**, and install it.
2. Open the same page again, choose the banks, and tap **Turn it on**.
3. Read what the phone will read, tap **I agree**, and allow SMS.

The page then shows how many of the owner's own messages of the last 30 days
it can read. That look back stays on the phone.

**When the phone will not install it.** Play Protect may stop an app that
reads messages when it comes from a browser, a chat or a file. Put it on from a
computer, with a USB cable:

1. On the phone: Settings → About phone, tap *Build number* seven times. Then
   Settings → System → Developer options → **USB debugging**, on.
2. On a Windows computer, once: open PowerShell and paste this. When it is
   done, close PowerShell and open a new one.

   ```powershell
   winget install --exact Google.PlatformTools
   ```

3. Plug the phone in, tap **Allow** on it, and in PowerShell:

   ```powershell
   curl.exe -LO https://YOUR-DOMAIN/suqe-owner.apk
   adb install -r suqe-owner.apk
   ```

It ends with `Success`, and everything in the app is still there. Turn USB
debugging off again afterwards.

If it ends with `INSTALL_FAILED_VERIFICATION_FAILURE`, Play Protect said no here
too. See that the phone is online and try once more. If it says the same, turn
off **Verify apps over USB** on the same page of the phone, install, and turn it
on again.

From the Play Store neither this nor the next step would be needed. Google has
to agree first that the app may read messages, and may say no.

**When Android greys SMS out.** From Android 13, an app from a website may not
be given SMS until its owner says so. The app shows the steps when it happens:
the app's page in the settings, **⋮**, **Allow restricted settings**, then
Permissions → SMS → Allow. Android 13 and 14 do not ask this of an app put on by
USB; Android 15 and later may ask it all the same. The **⋮** line is there only
after Android has said no once, so begin with **Turn it on**.

Any number of phones may read, each for its own banks. They are listed on the
same page and under *Settings* on the web, where a lost one can be stopped.

## At the till

After **Complete sale**, for telebirr, CBE Birr or a bank transfer:

- **The amount came in within the last 5 minutes, once.** It is the
  customer's. The till says so aloud and saves the sale.
- **Several came in with that amount, or it is older** (up to an hour). The
  till lists who paid, and whoever serves taps the customer's name.
- **Nothing came.** The till waits, and asks again every few seconds.
  **Type the number** looks up the number on the customer's phone.
  **Save without checking** always works, and the sale is on the list in the
  evening.

A cashier sees money of the amount they asked for and no other: what else
comes into the owner's account is not theirs to know.

One amount that came in belongs to one payment, and no payment number is taken
twice, in a sale or for a debt. A cancelled sale lets its money go again.

The phones speak, in the language of the app. The website waits and shows the
money, and does not speak.

## With no phone that reads

An owner with an iPhone, or who does not want a phone to read messages, turns
on **Ask for the payment number** on the same page. The till then asks for the
number on the customer's phone, refuses one that this shop has used before,
and opens the bank's own page for it where there is one. telebirr's page
answers only on a connection in Ethiopia, so the cashier's phone opens it; our
server never asks it.

This catches a message shown twice. It does not show that the money came.
Look at the bank's page, or in the account, for a large amount.

## In the evening

**More → End of day → Money that came in**, or *Money that came in* under End
of day on the web, for whoever may see the sales report:

- **Money without a sale** — tap it and choose the sale it was for, or whose
  debt.
- **Sales without money** — ask whoever sold it, and look in the account. The
  owner can mark one as seen there.
- **With a sale** — how each pair was found, and a way to take it apart.

Only the owner can put money aside that is not the shop's.

Pairs are also made without anybody: by the bank's number, or, 15 minutes
after the money came, by the same amount and way of paying within an hour of
each other. A sale counts as one without money after 15 minutes, and only for
a time when a phone was reading that bank's messages.

Money that no sale claimed may be from somebody who owes the shop. Where it can
only be one of them, it is taken off what they owe, and the owner is told. How
that is decided is in [debt-page.md](debt-page.md#when-they-pay).

Money that somebody took apart from a sale or a debt stays free. By itself it
goes only to something written down later, such as the same sale made again.

## What leaves the phone

| Leaves the phone | Stays on the phone |
| --- | --- |
| How much came in, and which bank | The message itself |
| The payer's name, and the last four digits of their number | The balance, and any account number |
| The bank's number for the payment | Messages from anybody but the chosen banks |
| When it came | What the bank says about money that went out |
| Every hour, that the phone is still there | How well the last 30 days were read |

- A message from anybody else is dropped before its text is looked at.
- The balance is never read: the amount and who paid are looked for only in
  what comes before the word for it.
- The phone keeps a message's amount and payer only until the server has it.
- The phone has a key of its own for this, which opens nothing else. The
  server keeps only a fingerprint of it. It stops working when the phone is
  stopped from the account, or when its owner leaves the shop or loses the
  right to change its settings.
- On the server a payer's name stays with the sale or the debt it paid. With
  neither it is forgotten after 90 days, and at once when the owner says that
  the money is not the shop's.
- When a bank's message cannot be read, the owner may choose to show it to
  support. Every word we do not know is hidden first, and every digit.

The privacy policy says the same (`web/src/lib/legal.ts`). Change both
together.

## When a bank words its messages differently

The wording is not in the app. It is in
`backend/app/data/bank_messages.json`, and phones fetch it from the server.

1. Put the message in `backend/tests/data/bank_message_examples.json`, with a
   made-up name, number and amount, and say what must be read from it.
2. Change or add a pattern, and raise `version` by one. The file says which
   signs a pattern may use, so that a phone reads it as the server does.
3. `pytest tests/test_bank_messages.py` in `backend`.
4. Update the server. Every phone has the new wording within the hour, and
   reads again what it could not read before.

A bank with `"seen": false` is one whose messages we have not seen. It is read
by the common patterns, and the app tells the owner so.

## What it cannot do

- **A sender's name can be faked** on some networks, so a message can be made
  up too. For a large amount, look in the account or at the bank's page.
- **It is as fast as the bank's message.** Some come minutes later.
- **Some phones stop apps to save power.** The app asks to be left alone, and
  looks through the inbox each hour and whenever it is opened. A phone not
  heard from for three hours is shown as quiet, and the till says so.
- **It does not read M-Pesa**, whose messages we have not seen.
- **The voice is a computer's**, put together from a clip for each word
  (`mobile/assets/voice`, `scripts/voice`). A person's voice can take its
  place, clip by clip.

## Where it is

| | |
| --- | --- |
| Rules of the match, phones, the evening | `backend/app/services/payment_check.py` |
| Reading a message, on the server | `backend/app/services/bank_messages.py` |
| The same on the phone, and passing it on | `mobile/android/bank_messages` |
| The owner's page, the till, the evening on the phone | `mobile/lib/screens/payment_check_screen.dart`, `widgets/money_wait.dart`, `screens/money_in_screen.dart` |
| The same on the web | `web/src/components/MoneyWait.tsx`, `web/src/app/cash/money-in` |
| Making both apps for a server | `deploy/app.sh`, `deploy/app-signer` |

To build the owner's app:

```sh
cd mobile && flutter build apk --android-project-arg ownersApp=true
```

What is tried on every change (`.github/workflows/app.yml`): the phone and the
server read the same examples to the same answers. Then, on Android 9 and
Android 15, with our own server beside it, the owner's app is put over the
usual one and turned on, and messages come in through the phone's modem: with
the app closed, without a connection, after the phone stopped the app, from a
stranger, while the till waits, and after the phone was stopped from the
account (`.github/scripts/owners-app.py`).
