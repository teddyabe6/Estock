# The brand kit

The logo, the posts and the print files for ሱቄ (Suqe), all drawn by one
command so a new name, offer or phone number reaches every one of them.

The mark is a shop's striped awning as the flap of a stitched pocket: ሱቄ
በኪሴ, "my shop in my pocket". It also answers ሱቅ በደረቴ, "a shop on my chest",
the tray many traders began with. Every picture has the same four parts, top
to bottom: the awning, one question, a real screen from the app, the pocket.

> **Before printing anything:** the name still has to be checked at the
> Ethiopian Intellectual Property Authority. Another Ethiopian app is called
> Suqe. The app itself still carries the older mark (a shopfront).

| Folder | What it is for |
| --- | --- |
| `logo/` | The logo for white, dark and yellow grounds, the icon, and one-ink versions; an SVG and a PNG of each |
| `posts/` | Nine posts, 1080 by 1350, for Telegram, Facebook and Instagram |
| `video-covers/` | Five first frames for short videos, 1080 by 1920 |
| `pages/` | Profile picture, Facebook cover, Google Play icon and banner |
| `print/` | A5 flyer, two window stickers, card; 3 mm more on each side for the printer to cut |

## Drawing it again

```sh
cd brand
npm install
node make.js                    # all of it, in a few seconds
node make.js --only posts       # logo, posts, video, pages, print or guide
```

It needs Playwright's Chromium, as the videos do, and for the guide ffmpeg
and pdftoppm.

- **`brand.json`** has the name, the offer and the contacts. While a contact
  is empty the flyer and the card have a line to write it on, and an empty
  box where the web address will be a code to scan.
- **`pictures.js`** has the words of every picture.
- **`lib.js`** draws the mark, the name, the awning and the pocket.
- **`screens/`** are real screens of the promo shop, taken with
  `node scripts/guide/shots.js --plain --language am --out DIR`. Use only a
  made-up shop's screens, and hide any phone number (`hide` in
  `pictures.js`): a made-up number may be somebody's real one.
- **`guide.js`** makes `guide/`, a page that shows all of this and says how to
  use it. It is not kept in git: draw the rest first, then it.

The letters are Noto Sans and Noto Sans Ethiopic, under the SIL Open Font
License (`fonts/OFL.txt`).
