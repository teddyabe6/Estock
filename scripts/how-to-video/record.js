#!/usr/bin/env node
/**
 * The how-to-use video: the phone app used the way a shop owner would use
 * it on their first day, in Amharic, with a short caption for every step.
 *
 *   node scripts/how-to-video/record.js --out how-to-use.mp4
 *
 * It opens a new shop, adds goods and a customer, sells for cash and on
 * credit, takes a credit payment, looks at the stock and adds a worker —
 * on the real app against a real server, so the video shows what the app
 * does today.  Chapters are written into the MP4, and each chapter is also
 * saved as a short clip of its own (--no-clips to skip).
 *
 * Needs:
 *   - the API running (./scripts/demo.sh, or uvicorn on :8001) and allowing
 *     http://127.0.0.1:8090 (CORS_ORIGINS);
 *   - the phone app built for the web against it:
 *       cd mobile && flutter build web --release --no-web-resources-cdn \
 *         --dart-define=API_BASE_URL=http://127.0.0.1:8001/api/v1
 *   - Playwright with Chromium (npm i playwright && npx playwright install chromium);
 *   - ffmpeg with libx264.
 *
 * Options: --out FILE   --app DIR (default mobile/build/web)   --port 8090
 *          --work DIR (frames; default a temporary folder)   --no-clips
 *          --dry (no recording, short pauses: to check every step works)
 */

const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright');

const ROOT = path.resolve(__dirname, '..', '..');

function options(argv) {
  const out = { clips: true, dry: false };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--no-clips') out.clips = false;
    else if (arg === '--dry') out.dry = true;
    else if (arg.startsWith('--')) out[arg.slice(2)] = argv[++i];
  }
  return out;
}

const opts = options(process.argv.slice(2));
const OUT = path.resolve(opts.out || 'how-to-use.mp4');
const APP_DIR = path.resolve(opts.app || path.join(ROOT, 'mobile', 'build', 'web'));
const PORT = Number(opts.port || 8090);
const WORK = path.resolve(opts.work || fs.mkdtempSync(path.join(os.tmpdir(), 'estock-video-')));
const DRY = opts.dry;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

// --------------------------------------------------------------------------
// Serving the built app, with the stage beside it (same origin, so the
// stage's fonts are the app's and the script can read the app's screen).
// --------------------------------------------------------------------------

const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
  '.ttf': 'font/ttf', '.otf': 'font/otf', '.woff2': 'font/woff2', '.png': 'image/png',
  '.svg': 'image/svg+xml', '.ico': 'image/x-icon',
};

function serve() {
  const server = http.createServer((req, res) => {
    let rel = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    if (rel === '/') rel = '/index.html';
    const file = rel === '/__stage.html'
      ? path.join(__dirname, 'stage.html')
      : path.join(APP_DIR, rel);
    if (rel !== '/__stage.html' && !file.startsWith(APP_DIR + path.sep)) {
      res.writeHead(403).end();
      return;
    }
    fs.readFile(file, (err, data) => {
      if (err) { res.writeHead(404).end(); return; }
      res.writeHead(200, {
        'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream',
        'Cache-Control': 'no-store',
      });
      res.end(data);
    });
  });
  return new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(PORT, '127.0.0.1', () => resolve(server));
  });
}

// --------------------------------------------------------------------------
// Recording: every frame Chrome paints, kept with the moment it was shown,
// so pauses last exactly as long as they did.
// --------------------------------------------------------------------------

class Recorder {
  constructor(page) {
    this.page = page;
    this.frames = [];
    this.marks = [];
    this.dir = path.join(WORK, 'frames');
  }

  async start() {
    fs.rmSync(this.dir, { recursive: true, force: true });
    fs.mkdirSync(this.dir, { recursive: true });
    this.cdp = await this.page.context().newCDPSession(this.page);
    this.cdp.on('Page.screencastFrame', async (frame) => {
      const file = path.join(this.dir, `f${String(this.frames.length + 1).padStart(6, '0')}.jpg`);
      fs.writeFileSync(file, Buffer.from(frame.data, 'base64'));
      this.frames.push({ file, t: frame.metadata.timestamp ?? Date.now() / 1000 });
      try {
        await this.cdp.send('Page.screencastFrameAck', { sessionId: frame.sessionId });
      } catch {
        // The page is closing.
      }
    });
    await this.cdp.send('Page.startScreencast', {
      format: 'jpeg', quality: 90, maxWidth: 1080, maxHeight: 1920, everyNthFrame: 1,
    });
  }

  /** The start of a chapter, for the MP4's chapter list and its clip. */
  mark(title, slug) {
    this.marks.push({ title, slug, t: Date.now() / 1000 });
  }

  async stop() {
    await sleep(500);
    await this.cdp.send('Page.stopScreencast');
    this.end = Date.now() / 1000;
  }

  /** The frames, each held until the next, as one H.264 video. */
  encode(out, title) {
    const frames = this.frames.sort((a, b) => a.t - b.t);
    if (frames.length === 0) throw new Error('No frames were recorded');
    const t0 = frames[0].t;
    const lines = [];
    frames.forEach((frame, i) => {
      const next = i + 1 < frames.length ? frames[i + 1].t : Math.max(this.end, frame.t + 2);
      lines.push(`file '${frame.file}'`, `duration ${Math.max(next - frame.t, 1 / 120).toFixed(4)}`);
    });
    // The concat format holds the last picture only if it is named twice.
    lines.push(`file '${frames[frames.length - 1].file}'`);
    const list = path.join(WORK, 'frames.txt');
    fs.writeFileSync(list, `${lines.join('\n')}\n`);

    const length = Math.max(this.end, frames[frames.length - 1].t + 2) - t0;
    const chapters = this.marks.map((mark, i) => ({
      ...mark,
      start: Math.max(0, mark.t - t0),
      end: i + 1 < this.marks.length ? this.marks[i + 1].t - t0 : length,
    }));
    const meta = [';FFMETADATA1', `title=${title}`];
    for (const chapter of chapters) {
      meta.push('[CHAPTER]', 'TIMEBASE=1/1000',
        `START=${Math.round(chapter.start * 1000)}`, `END=${Math.round(chapter.end * 1000)}`,
        `title=${chapter.title}`);
    }
    const metaFile = path.join(WORK, 'chapters.txt');
    fs.writeFileSync(metaFile, `${meta.join('\n')}\n`);

    execFileSync('ffmpeg', [
      '-y', '-hide_banner', '-loglevel', 'error',
      '-f', 'concat', '-safe', '0', '-i', list,
      '-i', metaFile, '-map', '0:v', '-map_metadata', '1', '-map_chapters', '1',
      '-vf', 'scale=1080:1920:flags=lanczos,fps=30,format=yuv420p',
      '-c:v', 'libx264', '-preset', 'slow', '-crf', '19', '-profile:v', 'high',
      '-movflags', '+faststart', out,
    ], { stdio: 'inherit' });
    return chapters;
  }
}

// --------------------------------------------------------------------------
// Using the app: find words on its screen, tap them, type into boxes.
// --------------------------------------------------------------------------

class Phone {
  constructor(page, app, recorder) {
    this.page = page;
    this.app = app;
    this.recorder = recorder;
  }

  async init() {
    this.offset = await this.page.evaluate(() => {
      const r = document.getElementById('app').getBoundingClientRect();
      return { x: r.left, y: r.top, w: r.width, h: r.height };
    });
  }

  /** The smallest thing on the phone's screen whose words are (or hold) [text]. */
  async find(text, { role, exact = false, input = false, bottom = false } = {}) {
    return this.app.evaluate(({ text, role, exact, input, bottom }) => {
      const pool = input
        ? [...document.querySelectorAll('input, textarea')]
        : [...document.querySelectorAll('flt-semantics')];
      const says = (n) => {
        const label = (n.getAttribute('aria-label') || '').trim();
        const own = input ? `${label} ${n.value || ''}` : (n.textContent || '').trim();
        return exact ? own === text || label === text : own.includes(text) || label.includes(text);
      };
      const hits = pool.filter((n) => {
        if (role && n.getAttribute('role') !== role) return false;
        if (!says(n)) return false;
        // The innermost match only: a list holds all its rows' words, and
        // would be "found" while the row itself is scrolled out of sight.
        if (!input && !role && [...n.querySelectorAll('flt-semantics')].some(says)) return false;
        const r = n.getBoundingClientRect();
        return !(r.width < 2 || r.height < 2 || r.bottom < 0 || r.top > window.innerHeight);
      }).map((n) => {
        const r = n.getBoundingClientRect();
        // Clamp to what is on screen: a row cut off by the bottom bar is
        // tapped on the part that shows.
        const top = Math.max(r.top, 0);
        const bottomEdge = Math.min(r.bottom, window.innerHeight);
        return { x: r.left + r.width / 2, y: (top + bottomEdge) / 2, area: r.width * r.height, top: r.top };
      });
      if (bottom) hits.sort((a, b) => b.top - a.top);
      else hits.sort((a, b) => a.area - b.area);
      return hits[0] || null;
    }, { text, role, exact, input, bottom });
  }

  async waitFor(text, opts = {}, timeout = 10000) {
    const until = Date.now() + timeout;
    for (;;) {
      const at = await this.find(text, opts);
      if (at) return at;
      if (Date.now() > until) {
        throw new Error(`Not on the screen: "${text}"`);
      }
      await sleep(250);
    }
  }

  async tapAt(x, y, wait = 900) {
    const px = this.offset.x + x;
    const py = this.offset.y + y;
    await this.page.evaluate(([x, y]) => window.stage.tap(x, y), [px, py]);
    await sleep(DRY ? 60 : 220);
    await this.page.mouse.click(px, py);
    await sleep(wait);
  }

  async tap(text, opts = {}) {
    const at = await this.waitFor(text, opts);
    await this.tapAt(at.x, at.y, opts.wait ?? 1100);
  }

  async type(label, value, opts = {}) {
    const at = await this.waitFor(label, { ...opts, input: true });
    await this.tapAt(at.x, at.y, 350);
    await this.page.keyboard.press('Control+A');
    await this.page.keyboard.type(String(value), { delay: DRY ? 5 : 85 });
    await sleep(opts.wait ?? 500);
  }

  /** One of the five tabs along the bottom. */
  async tab(label) {
    await this.tap(label, { exact: true, bottom: true, wait: 1800 });
  }

  async back() {
    await this.tap('ተመለስ', { exact: true, wait: 1500 });
  }

  /** Back, as many times as it takes, to the screens with the bottom tabs. */
  async backToTabs() {
    for (let i = 0; i < 5; i++) {
      if (await this.find('መነሻ', { exact: true, bottom: true })) return;
      await this.back();
      await sleep(500);
    }
    throw new Error('Could not get back to the tabs');
  }

  /**
   * Scroll until [text] sits clear of the bars at the top and the bottom:
   * something under the bottom bar is there in the page but cannot be
   * tapped.  [direction] says which way to look when it is not on screen.
   */
  async reveal(text, opts = {}, direction = 1) {
    for (let i = 0; i < 12; i++) {
      const at = await this.find(text, opts);
      if (at && at.y >= 90 && at.y <= 600) return at;
      await this.scroll(!at ? 240 * direction : at.y > 600 ? 240 : -240);
    }
    throw new Error(`Could not bring "${text}" into view`);
  }

  async scroll(dy) {
    await this.page.mouse.move(this.offset.x + this.offset.w / 2, this.offset.y + this.offset.h / 2);
    await this.page.mouse.wheel(0, dy);
    await sleep(900);
  }

  /** The + beside a line in the till's basket. */
  async plus(name) {
    const at = await this.app.evaluate((name) => {
      const line = [...document.querySelectorAll('flt-semantics')]
        .filter((n) => `${n.getAttribute('aria-label') || ''} ${n.textContent || ''}`.includes(name))
        .map((n) => n.getBoundingClientRect())
        .filter((r) => r.height > 2 && r.top >= 0)
        .sort((a, b) => a.width * a.height - b.width * b.height)[0];
      if (!line) return null;
      const middle = line.top + line.height / 2;
      const buttons = [...document.querySelectorAll('flt-semantics[role="button"]')]
        .map((n) => n.getBoundingClientRect())
        .filter((r) => r.width > 2 && Math.abs(r.top + r.height / 2 - middle) < 34)
        .sort((a, b) => b.right - a.right);
      const plus = buttons[0];
      return plus ? { x: plus.left + plus.width / 2, y: plus.top + plus.height / 2 } : null;
    }, name);
    if (!at) throw new Error(`No + beside "${name}"`);
    await this.tapAt(at.x, at.y, 700);
  }

  /** Everything written on the phone's screen, for a failure report. */
  async texts() {
    return this.app.evaluate(() => [...new Set(
      [...document.querySelectorAll('flt-semantics, input')]
        .map((n) => (n.getAttribute('aria-label') || n.textContent || '').trim())
        .filter(Boolean),
    )]);
  }
}

// --------------------------------------------------------------------------
// The story.  Captions follow the app's own rule for Amharic: short, every
// day words, and what to do next.
// --------------------------------------------------------------------------

function digits(n) {
  let out = '';
  for (let i = 0; i < n; i++) out += Math.floor(Math.random() * 10);
  return out;
}

function phoneNumber(prefix) {
  const d = `${prefix}${digits(10 - prefix.length)}`;
  return `${d.slice(0, 4)} ${d.slice(4, 6)} ${d.slice(6, 8)} ${d.slice(8, 10)}`;
}

async function story(page, phone, rec) {
  const say = async (text, ms) => {
    await page.evaluate((t) => window.stage.caption(t), text);
    const reading = Math.min(6000, Math.max(2600, 1500 + 70 * [...text].length));
    await sleep(DRY ? 150 : ms ?? reading);
  };
  const chapter = async (number, name, slug) => {
    await page.evaluate(() => window.stage.caption(''));
    await page.evaluate(([n, b]) => window.stage.card({ number: n, big: b }), [String(number), name]);
    rec.mark(`${number}. ${name}`, slug);
    await sleep(DRY ? 200 : 2600);
    await page.evaluate(([n, b]) => { window.stage.chapter(n, b); window.stage.card({}, false); }, [String(number), name]);
    await sleep(DRY ? 100 : 600);
  };

  const owner = phoneNumber('091');
  const customerPhone = phoneNumber('092');
  const worker = phoneNumber('093');
  const item = 'ውሃ 1 ሊትር';

  // The start.
  await page.evaluate(() => window.stage.card({
    logo: 'Estock',
    big: 'ሱቅዎን በስልክዎ ያስተዳድሩ',
    small: 'እንዴት እንደሚጠቀሙበት የሚያሳይ አጭር መመሪያ',
  }));
  rec.mark('Estock', 'intro');
  await sleep(DRY ? 200 : 4200);
  await page.evaluate(() => window.stage.card({}, false));
  await sleep(DRY ? 100 : 500);

  // 1. Opening a shop.
  await chapter(1, 'ሱቅ መክፈት', 'open-a-shop');
  await say('መጀመሪያ ሱቅዎን ይክፈቱ። «አዲስ ሱቅ ይክፈቱ»ን ይንኩ።');
  await phone.tap('አዲስ ሱቅ ይክፈቱ', { role: 'button', wait: 2000 });
  await say('የሱቁን ስም፣ ስምዎን፣ ስልክዎንና የይለፍ ቃል ያስገቡ።', 2200);
  await phone.type('የሱቁ ስም', 'ሰላም ሸቀጣሸቀጥ');
  await phone.type('ስምዎ', 'ሰላም ገብሩ');
  await phone.type('ስልክ ቁጥር', owner);
  await phone.type('የይለፍ ቃል ይምረጡ', 'selam-1234');
  await say('ኢሜይል አያስፈልግም። «ሱቁን ይክፈቱ»ን ይንኩ።');
  await phone.tap('ሱቁን ይክፈቱ', { role: 'button', wait: 1500 });
  await phone.waitFor('በኋላ', { role: 'button', exact: true }, 30000);
  await sleep(DRY ? 100 : 800);
  await say('ሱቅዎ ተከፈተ! የዕቃ ዓይነቶችና አላፊ ደንበኛ ተዘጋጅተውልዎታል።', 5200);
  await say('«በኋላ»ን ይንኩ። «መነሻ» ላይ ቀጥሎ የሚሠሩት ይታያል።', 2600);
  await phone.tap('በኋላ', { role: 'button', exact: true, wait: 1500 });
  await say('ለእያንዳንዱ ደረጃ ለምን እንደሚያስፈልግ ይነግርዎታል።', 4200);

  // 2. Adding goods.
  await chapter(2, 'ዕቃ ማስገባት', 'add-goods');
  await say('የሚሸጡትን ዕቃ ለማስገባት «ዕቃ ይጨምሩ»ን ይንኩ።');
  await phone.tap('ዕቃ ይጨምሩ', { role: 'button', wait: 2200 });
  await say('የዕቃውን ስም፣ የመሸጫ ዋጋና ስንት እንዳለዎት ያስገቡ።', 2400);
  await phone.type('ስሙ ማን ነው?', item);
  await phone.type('የመሸጫ ዋጋ', '20');
  await phone.type('አሁን ስንት አለዎት?', '48');
  await phone.scroll(300);
  await say('ዓይነቱን ይምረጡ፤ ለምሳሌ «መጠጦች»።', 2000);
  await phone.tap('ምን ዓይነት ነገር ነው?', { wait: 1500 });
  await sleep(DRY ? 100 : 1200);
  await phone.tap('መጠጦች', { exact: true, wait: 1200 });
  await say('«ይጨምሩት»ን ይንኩ።', 1800);
  await phone.tap('ይጨምሩት', { role: 'button', wait: 2500 });
  await say('ዕቃው ገብቷል። ስንት እንዳለዎት እዚህ ያያሉ።', 3800);
  await phone.back();
  await sleep(DRY ? 100 : 1200);

  // 3. Adding customers.
  await chapter(3, 'ደንበኛ ማስገባት', 'add-customers');
  await say('ቀጥሎ ደንበኞችዎን ያስገቡ። «ደንበኛ ይጨምሩ»ን ይንኩ።');
  await phone.tap('ደንበኛ ይጨምሩ', { role: 'button', wait: 2000 });
  await say('በዱቤ የሚገዙ ሰዎችን ስምና ስልክ ያስገቡ።', 2400);
  await phone.type('ስማቸው', 'ሀና ተስፋዬ');
  await phone.type('ስልክ ቁጥር', customerPhone);
  await say('«ይህን ደንበኛ ይጨምሩ»ን ይንኩ።', 2000);
  await phone.tap('ይህን ደንበኛ ይጨምሩ', { role: 'button', wait: 2500 });
  await phone.back();
  await say('ደንበኛው ገብቷል። «መነሻ» ቀጣዩን ደረጃ ያሳያል።', 3400);

  // 4. Selling.
  await chapter(4, 'መሸጥ', 'sell');
  await say('ለመሸጥ «መሸጥ ይጀምሩ»ን ወይም ከታች «ሽያጭ»ን ይንኩ።');
  await phone.tap('መሸጥ ይጀምሩ', { role: 'button', wait: 2000 });
  await say('የዕቃውን ስም መጻፍ ይጀምሩ፣ ከዚያ ዕቃውን ይንኩ።', 2400);
  await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ውሃ', { wait: 1200 });
  await phone.tap(item, { wait: 1300 });
  await say('ብዛቱን ለመጨመር «+»ን ይንኩ።', 2000);
  await phone.plus(item);
  await sleep(DRY ? 100 : 800);
  await say('ደንበኛው የሰጠዎትን ብር ይንኩ። መልሱን ያሳይዎታል።', 2600);
  await phone.tap('100.00', { exact: true, wait: 1800 });
  await say('«ሽያጩን ይጨርሱ»ን ይንኩ።', 1800);
  await phone.tap('ሽያጩን ይጨርሱ', { role: 'button', wait: 2200 });
  await say('ሽያጩ ተመዝግቧል። ዕቃውም ከክምችት ቀንሷል።', 3800);

  // 5. Selling on credit.
  await chapter(5, 'በዱቤ መሸጥ', 'sell-on-credit');
  await say('ዕቃውን እንደገና ይፈልጉና ብዛቱን ያስገቡ።', 2400);
  await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ውሃ', { wait: 1200 });
  await phone.tap(item, { wait: 1300 });
  await phone.plus(item);
  await phone.plus(item);
  await say('በዱቤ ሲሸጡ የተቀበሉትን ብር 0 ያድርጉ።', 2400);
  await phone.type('የተቀበሉት', '0', { wait: 1200 });
  await say('ዱቤውን የሚወስደውን ደንበኛ ይምረጡ።', 2200);
  await phone.tap('ይምረጡ', { role: 'button', exact: true, wait: 1800 });
  await phone.tap('ሀና ተስፋዬ', { wait: 1500 });
  await say('መቼ እንደሚከፍሉ ይምረጡ።', 2000);
  await phone.tap('የመክፈያ ቀን', { wait: 1500 });
  await phone.tap('በ7 ቀናት ውስጥ', { wait: 1500 });
  await say('«ሽያጩን ይጨርሱ»ን ይንኩ። ዱቤው ይመዘገባል።', 2400);
  await phone.tap('ሽያጩን ይጨርሱ', { role: 'button', wait: 2600 });

  // 6. Taking a credit payment.
  await chapter(6, 'ዱቤ መቀበል', 'take-a-payment');
  await phone.tab('መነሻ');
  await phone.reveal('ደንበኞች ያለባቸው');
  await say('ማን ምን ያህል ዕዳ እንዳለበት «መነሻ» ላይ ያያሉ።', 4000);
  await say('ደንበኛው ሲከፍል ዕዳውን ይንኩ፣ ከዚያ ደንበኛውን ይምረጡ።', 2600);
  await phone.tap('ደንበኞች ያለባቸው', { wait: 2500 });
  await phone.tap('ሀና ተስፋዬ', { wait: 2500 });
  await say('«ክፍያ ይቀበሉ»ን ይንኩ፣ የከፈሉትን ያስገቡ።', 2400);
  await phone.tap('ክፍያ ይቀበሉ', { role: 'button', wait: 1500 });
  await phone.type('ምን ያህል', '60', { wait: 900 });
  await phone.tap('60.00 ብር ይቀበሉ', { role: 'button', wait: 2500 });
  await say('ዕዳው ተከፍሏል።', 3000);
  await phone.backToTabs();
  await phone.reveal('ደንበኞች ያለባቸው');
  await say('«መነሻ» ላይም ዕዳው ተቀንሷል።', 3400);

  // 7. Stock.
  await chapter(7, 'ክምችት', 'stock');
  await phone.tab('ክምችት');
  await say('«ክምችት» ላይ ስንት እንደቀረ ያያሉ።', 3600);
  await say('ዕቃውን ሲነኩ ምን እንደደረሰበት ያያሉ።', 2200);
  await phone.tap(item, { wait: 2500 });
  await sleep(DRY ? 100 : 3000);
  await phone.backToTabs();

  // 8. Adding a worker.
  await chapter(8, 'ሰራተኛ መጨመር', 'add-a-worker');
  await phone.tab('መነሻ');
  await phone.reveal('ሰራተኛ ይጨምሩ', { role: 'button' }, -1);
  await say('ሰራተኛ ካለዎት «ሰራተኛ ይጨምሩ»ን ይንኩ።');
  await phone.tap('ሰራተኛ ይጨምሩ', { role: 'button', wait: 2200 });
  await phone.tap('ሰራተኛ ይጨምሩ', { role: 'button', wait: 1800 });
  await say('የሰራተኛውን ስምና ስልክ ያስገቡ።', 2200);
  await phone.type('ስማቸው', 'ዳዊት ኃይሌ');
  await phone.type('ስልክ ቁጥራቸው', worker);
  await phone.tap('ይጨምሩ፣ ኮዱንም ያግኙ', { role: 'button', wait: 2500 });
  await say('ይህን ኮድ ለሰራተኛው ይስጡ። በራሱ ስልክ ይገባበታል።', 5200);
  await phone.tap('ተከናውኗል', { role: 'button', exact: true, wait: 1500 });
  await phone.backToTabs();
  await say('«መነሻ» ላይ የተሠራው ምልክት ይደረግበታል።', 4200);

  // The end.
  await page.evaluate(() => window.stage.caption(''));
  await page.evaluate(() => window.stage.card({
    logo: 'Estock',
    big: 'መልካም ሽያጭ!',
    small: 'እርዳታ ሲፈልጉ «?» ምልክቱን ይንኩ።\nመመሪያው «ተጨማሪ» ውስጥ «ለመጀመር» ላይ አለ።',
  }));
  rec.mark('Estock', 'outro');
  await sleep(DRY ? 200 : 5200);
}

// --------------------------------------------------------------------------

async function main() {
  if (!fs.existsSync(path.join(APP_DIR, 'index.html'))) {
    throw new Error(`No built app in ${APP_DIR}: run flutter build web first (see the top of this file).`);
  }
  fs.mkdirSync(WORK, { recursive: true });
  const server = await serve();
  const browser = await chromium.launch({ args: ['--no-sandbox'] });
  const context = await browser.newContext({
    viewport: { width: 540, height: 960 },
    deviceScaleFactor: 2,
    locale: 'am-ET',
    timezoneId: 'Africa/Addis_Ababa',
  });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));

  await page.goto(`http://127.0.0.1:${PORT}/__stage.html`, { waitUntil: 'networkidle' });
  await page.evaluate(() => window.stage.fontsReady());
  const app = page.frame({ name: 'app' });
  // Flutter draws, then the accessibility tree is switched on so the
  // script can read the screen the way a screen reader would.
  await app.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
  await sleep(4000);
  await app.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());

  const rec = new Recorder(page);
  const phone = new Phone(page, app, rec);
  await phone.init();
  await phone.waitFor('አዲስ ሱቅ ይክፈቱ', { role: 'button' }, 30000);

  let failed = null;
  try {
    if (!DRY) await rec.start();
    await story(page, phone, rec);
  } catch (error) {
    failed = error;
    await page.screenshot({ path: path.join(WORK, 'failed.png') });
    console.error(`Stopped: ${error.message}`);
    console.error(`On the phone's screen:\n  ${(await phone.texts()).join('\n  ')}`);
  }
  if (!DRY) await rec.stop();
  await browser.close();
  server.close();
  if (errors.length) console.error('Page errors:', errors.slice(0, 5));
  if (failed) process.exit(1);
  if (DRY) {
    console.log('Every step worked.');
    return;
  }

  const chapters = rec.encode(OUT, 'Estock — እንዴት እንደሚጠቀሙበት');
  console.log(`Wrote ${OUT}`);
  for (const chapter of chapters) {
    const at = new Date(chapter.start * 1000).toISOString().slice(14, 19);
    console.log(`  ${at}  ${chapter.title}`);
  }
  if (opts.clips) {
    const base = OUT.replace(/\.mp4$/i, '');
    for (const [i, chapter] of chapters.entries()) {
      if (chapter.slug === 'intro' || chapter.slug === 'outro') continue;
      const clip = `${base}-${String(i).padStart(2, '0')}-${chapter.slug}.mp4`;
      execFileSync('ffmpeg', [
        '-y', '-hide_banner', '-loglevel', 'error',
        '-ss', chapter.start.toFixed(3), '-to', chapter.end.toFixed(3), '-i', OUT,
        '-map', '0:v', '-map_chapters', '-1',
        '-c:v', 'libx264', '-preset', 'slow', '-crf', '19', '-movflags', '+faststart', clip,
      ], { stdio: 'inherit' });
      console.log(`Wrote ${clip}`);
    }
  }
  if (!opts.work) fs.rmSync(WORK, { recursive: true, force: true });
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
