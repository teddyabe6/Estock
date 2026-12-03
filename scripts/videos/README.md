# The how-to-use video

`record.js` makes the "how to use Estock" video: the phone app, used the way
a shop owner would on their first day, in Amharic, with a short caption
under the phone for every step and a circle wherever the finger taps.

It records the real app against a real server, so when a screen changes,
run it again rather than editing the video.

| Chapter | What it shows |
| --- | --- |
| 1. ሱቅ መክፈት | Opening a shop with a phone number, and the welcome |
| 2. ዕቃ ማስገባት | Adding a product with its price, how many there are, and its kind |
| 3. ደንበኛ ማስገባት | Adding a customer who buys on credit |
| 4. መሸጥ | A cash sale: finding the product, +, the money handed over, the change |
| 5. በዱቤ መሸጥ | A credit sale: the customer and the day they will pay |
| 6. ዱቤ መቀበል | What customers owe, on Home, and taking a payment |
| 7. ክምችት | How many are left, and what happened to a product |
| 8. ሰራተኛ መጨመር | Adding a worker and the code they sign in with |

## Making it

1. Start the API (`./scripts/demo.sh`, or uvicorn on port 8001) so that it
   allows `http://127.0.0.1:8090` (`CORS_ORIGINS`).
2. Build the phone app for the web against it:

   ```sh
   cd mobile
   flutter build web --release --no-web-resources-cdn \
     --dart-define=API_BASE_URL=http://127.0.0.1:8001/api/v1
   ```

3. With Playwright's Chromium and ffmpeg (with libx264) installed:

   ```sh
   node scripts/how-to-video/record.js --out estock-how-to-use.mp4
   ```

It takes about seven minutes: the story plays in real time, then it is
encoded. The result is a 1080 × 1920 portrait MP4 with its chapters marked,
and one short clip per chapter beside it (`--no-clips` to skip them).
`--dry` runs every step with short pauses and no recording, to check that
the app still matches the story.

Each run opens a new shop with a made-up phone number on the server it
talks to, so point it at a demo server, never at real shops.

`stage.html` is the frame around the phone: the chapter at the top, the
caption underneath, the cards between chapters. Captions follow the app's
own rule for Amharic: at most twelve everyday words, saying what to do.
