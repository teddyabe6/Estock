# The guide's pictures

How to use ሱቄ (Suqe), step by step, is at `/guide` on the web app, in
Amharic and English. The words are in `web/src/lib/guide/`; this folder
takes the pictures beside them, from the real phone app.

| Script | Makes |
| --- | --- |
| `shots.js` | Every picture, in both languages, into `web/public/guide-shots/` |
| `pdf.js` | The whole guide as a PDF in each language, to pass on or print |

## When something in the app changes

`npm run check:guide` (in `web/`, and in CI) reads the guide beside the app
and fails on a button the app no longer has, a picture that is missing, a
topic linked to that is not there, or a role that may now do more or less
than the table of roles says. So:

1. **A button or a screen is renamed.** The check names the line. Change
   the words in `web/src/lib/guide/`, in both languages, and take that
   screen's pictures again.
2. **A screen looks different.** Nothing fails: take its pictures again.
3. **There is something new to explain.** Add a step, a part or a topic
   (`types.ts` says how they are written), a scene in `scenes.js` if it
   needs a picture, and name the picture in the step.

## Taking the pictures

Start the API and build the phone app as for the videos
([scripts/videos/README.md](../videos/README.md), "Before either"), then:

```sh
node scripts/guide/shots.js --sms-log api.log         # all of them
node scripts/guide/shots.js --only sell,credit        # one or two scenes
```

Add `--web http://localhost:3000`, the web app beside the same API, for the one
picture that is not of the phone app: the page a customer sees (`their-page`).
Start the API with `PUBLIC_BASE_URL=https://suqe.example.et`, so the link in the
picture of a reminder looks as it will.

The evening message needs a Telegram. `scripts/pretend-telegram.py` plays it;
start it first, then the API and the worker with the two settings it names, and
add `--telegram http://localhost:8200`. Nothing leaves your computer.

Each run opens new shops with made-up names on the server the app talks to,
so point it at a demo server. Two phones for each language work side by
side; all of them take about seven minutes. A scene that fails says what it
was looking for and saves the screen it saw, and the others carry on.

The picture of the code sent at sign-up (`open-code`) is only taken where
new shops confirm their number: turn on `verify_phone_at_signup` in the
console first, and off again after. The code is read from the API's log.

`web/src/lib/guide/shots.json` is written by the script: each picture's
size, and a mark of what is in it, which goes on the end of its address so
a browser that kept the old picture fetches the new one.

`--plain --out DIR` takes the same screens without the rings, for a poster or
a post ([brand/](../../brand/README.md)), and leaves the guide's own alone.

What must not be in a picture: a price of a plan, the account a shop pays its
plan into, or the number to call for support. All three are set in the console,
and somebody would trust the picture. The scenes crop them out. Every phone
number in them begins 0900 00, and the made-up shop's own accounts are nearly
all zeros, so that nobody calls them, or sends money there.

## The PDFs

```sh
cd web && npm run build && npm start &
node scripts/guide/pdf.js --address suqe.example.et --out-dir guides
```

`--address` is the live site's address, which the guide tells people to
type on a computer. The support contact at the foot is the one set in that
server's console. The same page, `/guide/all`, has a button to print it.
