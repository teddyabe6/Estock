/**
 * What the video scripts share: serving the built phone app beside a stage
 * page, recording every frame Chrome paints, and using the app the way a
 * person would — by the words on its screen.
 */

const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..', '..');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/** --flag value pairs, and the bare flags listed in [switches]. */
function options(argv, switches = []) {
  const out = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (!arg.startsWith('--')) continue;
    const name = arg.slice(2);
    if (switches.includes(name)) out[name] = true;
    else out[name] = argv[++i];
  }
  return out;
}

function workDir(given) {
  return path.resolve(given || fs.mkdtempSync(path.join(os.tmpdir(), 'suqe-video-')));
}

// --------------------------------------------------------------------------
// Serving the built app with the stage pages beside it — same origin, so a
// stage can use the app's own fonts and the script can read the app's screen.
// --------------------------------------------------------------------------

const TYPES = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.json': 'application/json', '.wasm': 'application/wasm', '.css': 'text/css',
  '.ttf': 'font/ttf', '.otf': 'font/otf', '.woff2': 'font/woff2', '.png': 'image/png',
  '.svg': 'image/svg+xml', '.ico': 'image/x-icon',
};

/** [pages] maps a path such as "/__stage.html" to a file beside these scripts. */
function serve({ appDir, port, pages }) {
  if (!fs.existsSync(path.join(appDir, 'index.html'))) {
    throw new Error(`No built app in ${appDir}: run flutter build web first (see README.md).`);
  }
  const server = http.createServer((req, res) => {
    let rel = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    if (rel === '/') rel = '/index.html';
    const page = pages[rel];
    const file = page ? path.join(__dirname, page) : path.join(appDir, rel);
    if (!page && !file.startsWith(appDir + path.sep)) {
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
    server.listen(port, '127.0.0.1', () => resolve(server));
  });
}

// --------------------------------------------------------------------------
// Recording: every frame Chrome paints, kept with the moment it was shown,
// so pauses last exactly as long as they did.
// --------------------------------------------------------------------------

class Recorder {
  constructor(page, dir) {
    this.page = page;
    this.work = dir;
    this.frames = [];
    this.marks = [];
    this.dir = path.join(dir, 'frames');
  }

  async start() {
    fs.rmSync(this.dir, { recursive: true, force: true });
    fs.mkdirSync(this.dir, { recursive: true });
    this.frames = [];
    this.marks = [];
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

  /** The frames, each held until the next, as one H.264 video; its chapters. */
  encode(out, title) {
    const frames = this.frames.sort((a, b) => a.t - b.t);
    if (frames.length === 0) throw new Error('No frames were recorded');
    const t0 = frames[0].t;
    // Where the video starts and how long it is, for anything timed to it.
    this.t0 = t0;
    const lines = [];
    frames.forEach((frame, i) => {
      const next = i + 1 < frames.length ? frames[i + 1].t : Math.max(this.end, frame.t + 2);
      lines.push(`file '${frame.file}'`, `duration ${Math.max(next - frame.t, 1 / 120).toFixed(4)}`);
    });
    // The concat format holds the last picture only if it is named twice.
    lines.push(`file '${frames[frames.length - 1].file}'`);
    const list = path.join(this.work, 'frames.txt');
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
    const metaFile = path.join(this.work, 'chapters.txt');
    fs.writeFileSync(metaFile, `${meta.join('\n')}\n`);

    execFileSync('ffmpeg', [
      '-y', '-hide_banner', '-loglevel', 'error',
      '-f', 'concat', '-safe', '0', '-i', list,
      '-i', metaFile, '-map', '0:v', '-map_metadata', '1',
      ...(chapters.length ? ['-map_chapters', '1'] : []),
      '-vf', 'scale=1080:1920:flags=lanczos,fps=30,format=yuv420p',
      '-c:v', 'libx264', '-preset', 'slow', '-crf', '19', '-profile:v', 'high',
      '-movflags', '+faststart', out,
    ], { stdio: 'inherit' });
    return chapters;
  }
}

/** How long a video file runs, in seconds. */
function duration(file) {
  return Number(execFileSync('ffprobe', [
    '-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', file,
  ], { encoding: 'utf8' }).trim());
}

/**
 * Part of a recorded video, re-encoded so it starts on the very frame.  Its
 * sound, if it has any, fades in and out rather than starting mid-note.
 */
function cut(video, start, end, out) {
  const sound = execFileSync('ffprobe', [
    '-v', 'error', '-select_streams', 'a', '-show_entries', 'stream=index', '-of', 'csv=p=0', video,
  ], { encoding: 'utf8' }).trim() !== '';
  const fade = `afade=t=in:st=0:d=0.3,afade=t=out:st=${Math.max(0, end - start - 0.8).toFixed(3)}:d=0.8`;
  execFileSync('ffmpeg', [
    '-y', '-hide_banner', '-loglevel', 'error',
    '-ss', start.toFixed(3), '-to', end.toFixed(3), '-i', video,
    '-map', '0:v', ...(sound ? ['-map', '0:a', '-af', fade, '-c:a', 'aac', '-b:a', '192k'] : []),
    '-map_chapters', '-1',
    '-c:v', 'libx264', '-preset', 'slow', '-crf', '19', '-movflags', '+faststart', out,
  ], { stdio: 'inherit' });
}

// --------------------------------------------------------------------------
// Using the app: find words on its screen, tap them, type into boxes.
// --------------------------------------------------------------------------

const AMHARIC = { home: 'መነሻ', back: 'ተመለስ' };
const ENGLISH = { home: 'Home', back: 'Back' };

class Phone {
  constructor(page, app, { dry = false, words = AMHARIC } = {}) {
    this.page = page;
    this.app = app;
    this.dry = dry;
    // The two things every screen says, in the language the app is in.
    this.words = words;
    // Moments for the soundtrack — taps, keys — on the recording's clock.
    this.cues = [];
  }

  /** Remember a moment for the soundtrack: [kind] at [at] (now). */
  cue(kind, at = Date.now() / 1000) {
    this.cues.push({ kind, t: at });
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
        return {
          x: r.left + r.width / 2, y: (top + bottomEdge) / 2, area: r.width * r.height,
          left: r.left, top: r.top, width: r.width, height: r.height,
        };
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

  /** A circle where the finger goes; [click] false only points. */
  async tapAt(x, y, wait = 900, click = true) {
    const px = this.offset.x + x;
    const py = this.offset.y + y;
    await this.page.evaluate(([x, y]) => window.stage.tap(x, y), [px, py]);
    await sleep(this.dry ? 60 : 220);
    // A touch, as on a phone: a mouse click would leave hover tooltips, and
    // keyboard-style focus shading on whatever was tapped once it is back.
    if (click) {
      this.cue('tap');
      await this.page.touchscreen.tap(px, py);
    }
    await sleep(wait);
  }

  async tap(text, opts = {}) {
    const at = await this.waitFor(text, opts);
    await this.tapAt(at.x, at.y, opts.wait ?? 1100);
  }

  /** Show where something is without pressing it — a link that would leave the app. */
  async point(text, opts = {}) {
    const at = await this.waitFor(text, opts);
    await this.tapAt(at.x, at.y, opts.wait ?? 900, false);
  }

  /**
   * Tap [text], which opens the phone's picker of files — a photo from the
   * gallery — and pick [file] in it, as a person choosing a picture would.
   */
  async chooseFile(text, file, opts = {}) {
    const chooser = this.page.waitForEvent('filechooser', { timeout: 15000 });
    await this.tap(text, { ...opts, wait: 300 });
    await (await chooser).setFiles(file);
    await sleep(opts.wait ?? 2000);
  }

  /** The first sum of money written after [label]: the figure under a heading. */
  async figureAfter(label) {
    const texts = await this.texts();
    const i = texts.findIndex((t) => t.includes(label));
    if (i < 0) throw new Error(`Not on the screen: "${label}"`);
    const rest = [texts[i].slice(texts[i].indexOf(label) + label.length), ...texts.slice(i + 1)];
    for (const text of rest) {
      const found = text.match(/\d[\d,]*\.\d\d/);
      if (found) return found[0];
    }
    throw new Error(`No sum of money after "${label}"`);
  }

  async type(label, value, opts = {}) {
    const at = await this.waitFor(label, { ...opts, input: true });
    await this.tapAt(at.x, at.y, 350);
    await this.page.keyboard.press('Control+A');
    for (const letter of String(value)) {
      this.cue('key');
      await this.page.keyboard.type(letter);
      await sleep(this.dry ? 5 : opts.delay ?? 85);
    }
    await sleep(opts.wait ?? 500);
  }

  /** One of the five tabs along the bottom — its name may carry a count. */
  async tab(label) {
    await this.tap(label, { bottom: true, wait: 1800 });
  }

  async back(wait = 1500) {
    await this.tap(this.words.back, { exact: true, wait });
  }

  /**
   * Back, as many times as it takes, to the screens with the bottom tabs —
   * checking after each step, so a slow transition is never backed twice.
   */
  async backToTabs() {
    for (let i = 0; i < 5; i++) {
      if (await this.find(this.words.home, { exact: true, bottom: true })) return;
      await this.back(900);
    }
    throw new Error('Could not get back to the tabs');
  }

  /**
   * Scroll until [text] sits clear of the bars at the top and the bottom:
   * something under the bottom bar is there in the page but cannot be
   * tapped.  [direction] says which way to look when it is not on screen;
   * [opts.lowest] how far down is clear, on a form with a bar of its own.
   */
  async reveal(text, opts = {}, direction = 1) {
    for (let i = 0; i < 16; i++) {
      const at = await this.find(text, opts);
      // Without the bottom tabs, the whole height can be tapped — a
      // screen's own buttons often sit in a bar along its foot.
      const tabs = await this.find(this.words.home, { exact: true, bottom: true });
      const lowest = opts.lowest ?? (tabs ? 600 : 700);
      if (at && at.y >= 90 && at.y <= lowest) return at;
      // A long swipe while it is out of sight, without lingering on what
      // passes; short ones to settle it.
      if (!at) await this.scroll(1200 * direction, 250);
      else await this.scroll(at.y > lowest ? 240 : -240);
    }
    throw new Error(`Could not bring "${text}" into view`);
  }

  /**
   * Scroll by [dy], in the mouse-wheel turns the stories were written in:
   * the screen moves a quarter of it.  Done with a finger, held still
   * before it lifts so the page goes that far and no further.  A mouse
   * would put the app in its desktop mode, where whatever was last tapped
   * stays shaded as if a keyboard had moved there.
   */
  async scroll(dy, settle = 700) {
    if (!dy) return;
    this.cdp = this.cdp || await this.page.context().newCDPSession(this.page);
    const content = dy / 4;
    // A drag only starts to scroll once the finger has moved past the slop.
    const reach = content + Math.sign(content) * 25;
    const x = this.offset.x + this.offset.w / 2;
    const y0 = this.offset.y + this.offset.h / 2 + reach / 2;
    const steps = Math.max(6, Math.round(Math.abs(reach) / 12));
    const touch = (type, y) => this.cdp.send('Input.dispatchTouchEvent', {
      type, touchPoints: y === undefined ? [] : [{ x, y }],
    });
    await touch('touchStart', y0);
    for (let i = 1; i <= steps; i++) {
      await touch('touchMove', y0 - (reach * i) / steps);
      await sleep(this.dry ? 4 : 16);
    }
    await sleep(160);
    await touch('touchEnd');
    await sleep(this.dry ? 250 : settle);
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

/**
 * A fresh browser tab on a stage page, with the app booted inside it and
 * its accessibility tree switched on, so the script can read the screen
 * the way a screen reader would.
 */
async function openStage(browser, url, { dry = false, language = 'am' } = {}) {
  const context = await browser.newContext({
    viewport: { width: 540, height: 960 },
    deviceScaleFactor: 2,
    hasTouch: true,
    // The app opens in the phone's own language when it is one it speaks.
    locale: language === 'am' ? 'am-ET' : 'en-US',
    timezoneId: 'Africa/Addis_Ababa',
  });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.goto(url, { waitUntil: 'networkidle' });
  await page.evaluate(() => window.stage.fontsReady());
  const app = page.frame({ name: 'app' });
  await app.waitForSelector('flt-semantics-placeholder', { state: 'attached', timeout: 60000 });
  await sleep(4000);
  await app.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  const phone = new Phone(page, app, { dry, words: language === 'am' ? AMHARIC : ENGLISH });
  await phone.init();
  return { context, page, app, phone, errors };
}

/**
 * A picture drawn from [html] (one element with the id "pic") on a stage
 * page at [url], for its fonts, and saved as a PNG at [file].
 */
async function picture(browser, url, html, file) {
  const page = await browser.newPage({ viewport: { width: 700, height: 700 }, deviceScaleFactor: 1 });
  await page.goto(url);
  await page.evaluate((h) => {
    document.body.innerHTML = h;
    document.body.style.margin = '0';
    document.body.style.background = '#ffffff';
  }, html);
  await page.evaluate(() => document.fonts.ready);
  await page.locator('#pic').screenshot({ path: file });
  await page.close();
}

/**
 * The newest code a demo server "sent" by SMS to [phone]: with no SMS
 * provider set up, it writes each message to its log instead.
 */
async function smsCode(logFile, phone, timeout = 15000) {
  // The log has +2519…; the screen had 0912 34 56 78.
  const number = phone.replace(/\D/g, '').replace(/^0/, '');
  const until = Date.now() + timeout;
  for (;;) {
    const lines = fs.readFileSync(logFile, 'utf8').split('\n')
      .filter((line) => line.includes('SMS not sent') && line.includes(number));
    const code = (lines.pop() || '').split('text=')[1]?.match(/\b\d{6}\b/);
    if (code) return code[0];
    if (Date.now() > until) throw new Error(`No SMS code for ${phone} in ${logFile}`);
    await sleep(300);
  }
}

function digits(n) {
  let out = '';
  for (let i = 0; i < n; i++) out += Math.floor(Math.random() * 10);
  return out;
}

/**
 * A mobile number, written the way people write them, that nobody takes for a
 * real one: it is seen in a film or a picture.
 */
function phoneNumber() {
  const d = `090000${digits(4)}`;
  return `${d.slice(0, 4)} ${d.slice(4, 6)} ${d.slice(6, 8)} ${d.slice(8, 10)}`;
}

module.exports = {
  ROOT, sleep, options, workDir, serve, Recorder, cut, duration, Phone, openStage, phoneNumber,
  picture, smsCode,
};
