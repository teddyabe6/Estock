# Videos

Two kinds of video, both recorded on the real phone app in Amharic, against
a real server. When a screen changes, run the script again rather than
editing the video.

| Script | Makes |
| --- | --- |
| `how-to.js` | The "how to use ሱቄ" video: a shop owner's first day, step by step |
| `promo.js` | Short promotional videos, one per feature |

`lib.js` is what they share: a small web server for the built app, the
recorder (screencast frames → H.264 MP4 with chapters), and a hand that
finds things on the phone's screen by what they say and taps them — and
picks a picture when the app opens the phone's photos.  `pictures.js`
draws the pictures the films use (a product's photo, the promo shop's
logo), so none of them is anybody else's.  `soundtrack.js` makes the
promos' music and the sound of each tap.

## Before either

1. Start the API (`./scripts/demo.sh`, or uvicorn on port 8001) so that it
   allows `http://127.0.0.1:8090` (`CORS_ORIGINS`), with
   `DEFAULT_TRIAL_DAYS=90` so sign-up offers the three free months the live
   server does, and its log written to a file (see the how-to's SMS code).
   With uvicorn, also set `API_BASE_URL=http://127.0.0.1:8001/api/v1`:
   photos and logos are linked from that address, and `backend/.env` points
   it at port 8000, where they would not load. `demo.sh` sets it itself.
2. Build the phone app for the web against it:

   ```sh
   cd mobile
   flutter build web --release --no-web-resources-cdn \
     --dart-define=API_BASE_URL=http://127.0.0.1:8001/api/v1
   ```

3. Have Playwright's Chromium and ffmpeg (with libx264) installed, and
   nothing else on port 8090: the scripts serve the app there themselves.

Every run opens new shops with made-up phone numbers on the server the app
talks to, so point it at a demo server, never at one with real shops.

`--dry` runs every step with short pauses and no recording, to check that
the app still matches the story. It is the quick way to find a step a
change in the app has broken.

## The how-to-use video

```sh
node scripts/videos/how-to.js --out suqe-how-to-use.mp4 --sms-log api.log
```

The phone app used the way a shop owner would on their first day, with a
short caption under the phone for every step and a circle wherever the
finger taps. It takes about twelve minutes: the story plays in real time,
then it is encoded.

Where the server asks new shops to confirm their number by SMS
(`verify_phone_at_signup`), the video shows that step too. A demo server
has no SMS provider and writes each message to its log instead; give that
log as `--sms-log` and the code is read from it. Without the switch on,
the step is not there and `--sms-log` is not needed. The result is a 1080 × 1920 portrait MP4 with its
chapters marked, and one short clip per chapter beside it (`--no-clips` to
skip them).

It has a calm soundtrack (see Sound, below): no drums, quieter than the
promos, changing every eight bars so four minutes never drone, a chime as
each chapter begins and the last chord on the closing card, with a click on
every tap and a tick on every key. The chapter clips keep the sound, faded
in and out. `--music` and `--silent` work as they do for the promos.

| Chapter | What it shows |
| --- | --- |
| 1. ሱቅ መክፈት | Opening a shop with a phone number, the code by SMS, three months free, and the welcome |
| 2. ዕቃ ማስገባት | Adding a product with its price, how many there are, its kind, and its photo |
| 3. ደንበኛ ማስገባት | Adding a customer who buys on credit |
| 4. መሸጥ | A cash sale: finding the product, +, the money handed over, the change |
| 5. በሁለት መንገድ መክፈል | Paid two ways: part cash, the rest by Telebirr |
| 6. በዱቤ መሸጥ | A credit sale: the customer and the day they will pay |
| 7. ዱቤ መቀበል | What customers owe, on Home, and taking a payment |
| 8. ፕሮፎርማ ማዘጋጀት | A proforma for a customer who asked: who for, what and how many, send it, share the link, turn it into a sale when they pay |
| 9. ዕቃ ሲገዙ | A purchase: what came in, how many, the cost, a new supplier; the stock goes up |
| 10. ክምችት | How many are left, and what came in and went out |
| 11. ወጪ መመዝገብ | An expense, and where the money went |
| 12. የቀኑ መዝጊያ | The end of the day: the money by each way of paying, and the drawer counted |
| 13. ሰራተኛ መጨመር | Adding a worker and the code they sign in with |

`stage.html` is the frame around the phone: the chapter at the top, the
caption underneath, the cards between chapters. Captions follow the app's
own rule for Amharic: at most twelve everyday words, saying what to do.

## The promotional videos

```sh
node scripts/videos/promo.js --out-dir promo-videos [--only soon,stock,credit] \
  [--contact "0911 000 000 · suqe.et"]
```

One video for each feature, 30 to 60 seconds, made to be posted on
Telegram, TikTok or Facebook: a question to open with, a big headline over
each moment of the app doing the job, and the ሱቄ name with the three free
months to close (`OFFER` in `promo.js`, which should say what
`DEFAULT_TRIAL_DAYS` gives on the live server). `--contact` adds a line under the closing card, such as a
phone number or a link.

| Video | What it shows |
| --- | --- |
| `suqe-coming-soon.mp4` (`--only soon`) | The teaser, about 35 seconds: five questions every shop owner knows — stock that runs out unseen, proformas that are a chore to prepare, credit forgotten, money that does not add up at night, not knowing who sold what — cut in on deep hits; the app in quick glimpses; then ሱቄ — በቅርቡ, COMING SOON |
| `suqe-promo-stock.mp4` (ክምችት) | Stock in every branch, warnings before it runs out, a product's photo for the online shop, its history, a branch asking another for stock |
| `suqe-promo-proforma.mp4` (ፕሮፎርማ) | Price requests from the online shop, sending a proforma, the customer's payment slip, turning it into a sale |
| `suqe-promo-sales.mp4` (የሽያጭ ቁጥጥር) | Today's sales and profit from anywhere, who sold what, the receipt, the month's report, what each worker may do |
| `suqe-promo-credit.mp4` (ዱቤ) | Who owes what, the overdue first, calling them, taking a payment, what the shop owes its suppliers |
| `suqe-promo-money.mp4` (ግዢና ወጪ) | A purchase that fills the shelves, each with its number, an expense, where the money went, and the profit after expenses |
| `suqe-promo-close.mp4` (የቀኑ መዝጊያ) | The end of the day: the money by each way of paying, what should be in the drawer, the count and the difference |
| `suqe-promo-together.mp4` (አብረው የሚሄዱ) | The till suggesting what goes with an item, turned on once in the shop's details; a tap adds it; the owner's own picks first |
| `suqe-promo-overview.mp4` | All of it in one: a quick sale paid two ways, stock, the online shop, credit, and a list of what ሱቄ does |

### Sound

Every video has music and the sound of the phone: a click on every tap, a
soft tick for every key typed, and a note as each item on the list card is
ticked. `soundtrack.js` makes all of it, note by note, so there is no
recording of anybody else's in it: nothing to license or credit. The tune is
in F major, with a mallet melody in the major pentatonic, the scale of the
major tizita mode. Its tempo is fitted to each video so that the beat comes
in as the app appears and the last chord lands as the closing card does.

| Style | For | How it goes |
| --- | --- | --- |
| promo | the feature promos | about 115 beats a minute; drums, then claps and the arpeggio, then the tune, come in one after another; -16 LUFS |
| teaser | the coming-soon video | every part from the first bar, and a deep hit under each question; -17 LUFS |
| calm | the how-to | about 90 beats a minute, no drums, the parts taking turns every eight bars, a chime at each chapter; -20 LUFS |

Peaks stay under -1 dBFS after encoding.

The recorder notes when each tap and key happened on the same clock as the
frames, so the sounds land on the picture. `--music track.mp3` uses a track
of your own instead, looped or cut to length and faded, with the clicks on
top; `--silent` leaves the videos without sound.

The online shop's link shows in the proforma and overview videos, so start
the API with `PUBLIC_BASE_URL` set to the address customers will really
use (for example `PUBLIC_BASE_URL=https://suqe.et`), or the link reads
`localhost:3000/shop/abeba`.

Each video is filmed in its own new copy of a busy shop, so none depends on
what another did. `promo_shop.py` makes that shop through the backend's own
services, by the same rules as the app: two branches, three workers, Amharic
products, two weeks of sales by different workers, credit (one overdue), a
return, a branch asking another for stock, items running low, and an online
shop at `/shop/abeba` with price requests waiting and a proforma already
paid for (its goods are kept back from the other sales, so turning it into
a sale on camera never runs short), two weeks of expenses, the owner's
picks of what goes with teff flour, and a logo. Today's counter sales are
mostly cash, so the end-of-day drawer has something to count. It can
also be run on its own to look around such a shop:

```sh
cd backend && ../.venv/bin/python ../scripts/videos/promo_shop.py
```

With `--payment-check` its owner's phone has read the bank's messages for ten
days ([docs/payment-check.md](../../docs/payment-check.md)), and today has one
transfer without a sale and one sale without its money.

`promo-stage.html` is the frame: the feature's name and the headline over
the phone, and the full-screen cards for the opening question, the list and
the close. Headlines are short, in everyday Amharic, and say what the shop
owner gets; words between `*stars*` are picked out in amber.
