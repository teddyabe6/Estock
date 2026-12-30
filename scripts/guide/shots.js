#!/usr/bin/env node
/**
 * The pictures in the guide (web/src/lib/guide), taken from the real phone
 * app: each scene leads the app to a screen, rings what to tap, and saves
 * the part of the screen that matters — in Amharic and in English.
 *
 *   node scripts/guide/shots.js [--only sell,credit] [--language am]
 *
 * Run it again when a screen changes; README.md says what to start first.
 *
 * Options: --only SCENES      only these (see SCENES below)
 *          --language am|en   one language (both, side by side, by default)
 *          --out DIR          default web/public/guide-shots
 *          --app DIR          default mobile/build/web   --port 8090
 *          --sms-log FILE     the API's log, for the code sent at sign-up
 *          --web ADDRESS      the website beside the same server, for the
 *                             page a customer sees (http://localhost:3000)
 *          --telegram ADDRESS scripts/pretend-telegram.py, for the evening
 *                             message (http://localhost:8200)
 *          --keep             leave out nothing: PNGs beside the pictures
 *          --plain            no rings, and the guide's list left as it is:
 *                             for a poster or a post, with --out elsewhere
 */

const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright');

const {
  ROOT, sleep, options, serve, openStage, picture, smsCode,
} = require('../videos/lib');
const pictures = require('../videos/pictures');

const opts = options(process.argv.slice(2), ['keep', 'plain']);
if (opts.plain && !opts.out) throw new Error('--plain needs --out: the guide keeps its rings');
const OUT = path.resolve(opts.out || path.join(ROOT, 'web', 'public', 'guide-shots'));
const APP = path.resolve(opts.app || path.join(ROOT, 'mobile', 'build', 'web'));
const PORT = Number(opts.port || 8090);
const LIST = path.join(ROOT, 'web', 'src', 'lib', 'guide', 'shots.json');
const WORK = fs.mkdtempSync(path.join(os.tmpdir(), 'suqe-guide-'));
const SMS_LOG = opts['sms-log'];
const WEB = opts.web?.replace(/\/+$/, '');
const TELEGRAM = opts.telegram?.replace(/\/+$/, '');

/** The app's screen, in its own points: a common small phone. */
const WIDTH = 360;
const HEIGHT = 720;

/** What each language's shop and people are called, where a scene types it. */
const NAMES = {
  am: {
    shop: 'ሰላም ሸቀጣሸቀጥ', owner: 'ሰላም ገብሩ', tea: 'ሻይ ቅጠል 100 ግራም', carton: 'ካርቶን',
    water: 'ውሃ 1 ሊትር', sugar: 'ስኳር 50 ኪሎ', teff: 'ጤፍ ዱቄት 25 ኪሎ', berbere: 'በርበሬ 1 ኪሎ',
    oil: 'የሱፍ ዘይት 5 ሊትር', pasta: 'ፓስታ 500 ግራም', cement: 'ሲሚንቶ 50 ኪሎ',
    steel: 'ፌሮ ብረት 12 ሚሜ', food: 'ምግብና እህል',
    grain: 'ሀይላንድ እህል አቅራቢ', hana: 'ሀና ተስፋዬ', yonas: 'ዮናስ አለሙ', betelhem: 'ቤተልሔም ካሳ',
    hotel: 'ዳና ሆቴል', worker: 'ማርታ በቀለ', customer: 'አለማየሁ ደስታ', main: 'መርካቶ ዋና ቅርንጫፍ',
    why: 'የተሳሳተ ዕቃ', slip: ['የገንዘብ ማስተላለፊያ ደረሰኝ', 'ተሳክቷል', 'ከ', 'ለ', 'ቀን', 'ዛሬ፣ ጠዋት 4:20', 'መለያ ቁጥር'],
    shopName: 'አበባ ጅምላና ችርቻሮ', boss: 'አበባ ተክሌ', whatFor: 'ስኳርና ዘይት',
  },
  en: {
    shop: 'Selam Mini Market', owner: 'Selam Gebru', tea: 'Tea leaves 100g', carton: 'Carton',
    water: 'Water 1L', sugar: 'Sugar 50kg', teff: 'Teff flour 25kg', berbere: 'Berbere 1kg',
    oil: 'Sunflower oil 5L', pasta: 'Pasta 500g', cement: 'Cement 50kg',
    steel: 'Steel bar 12mm', food: 'Food and grain',
    grain: 'Highland Grain Suppliers', hana: 'Hana Tesfaye', yonas: 'Yonas Alemu', betelhem: 'Betelhem Kassa',
    hotel: 'Dana Hotel', worker: 'Marta Bekele', customer: 'Alemayehu Desta', main: 'Merkato main branch',
    why: 'Wrong item', slip: ['Money transfer receipt', 'Successful', 'From', 'To', 'Date', 'Today, 10:20', 'Reference'],
    shopName: 'Abeba Wholesale & Retail', boss: 'Abeba Tekle', whatFor: 'Sugar and oil',
  },
};

/** What is written under each line of More. */
const MORE = {
  Sales: 'Find a sale, its receipt or a refund',
  Customers: 'Who they are, what they bought, what they owe',
  Suppliers: 'Who you buy from, and what you owe them',
  Purchases: 'What you bought, each with its number',
  Expenses: 'Rent, wages, transport: where the money goes.',
  Receivables: 'What customers owe you',
  'Where customers pay': 'Your telebirr and bank account numbers',
  'End of day': "The day's money, and counting the drawer",
  'Count five items': 'Two minutes a day. The app picks them.',
  'Evening message': 'All is good, or where to look',
  'Payment check': 'See that the money really came in',
  Reports: 'Sales, profit, stock and money owed',
  Staff: 'Add a worker, or give a code for a forgotten password',
  'Price rule': 'How much to add to the cost',
  'Prices to look at': 'What sells too cheaply, and raising prices',
  'Shop details': 'Name, phone, TIN and rules',
  Subscription: 'Your plan, bills and what is owed',
  'Waiting to sync': 'Waiting to sync',
};

// --------------------------------------------------------------------------
// Taking a picture
// --------------------------------------------------------------------------

class Camera {
  constructor(language, stage, t) {
    this.language = language;
    this.page = stage.page;
    this.app = stage.app;
    this.phone = stage.phone;
    this.context = stage.context;
    this.t = t;
    this.names = NAMES[language];
    this.taken = {};
    // Where its server is, from what the app asks of it.
    this.context.on('request', (request) => {
      this.api = request.url().match(/^.*\/api\/v1(?=\/)/)?.[0] ?? this.api;
    });
  }

  /** Nothing but the app in the frame: no phone, no captions, no round corners. */
  async bare() {
    await this.page.addStyleTag({
      content: `#top, #caption, #card { display: none !important; }
        #phone { border: 0 !important; border-radius: 0 !important; box-shadow: none !important; left: 0 !important; top: 0 !important; }
        .guide-ring { position: absolute; z-index: 50; border: 3px solid #f59e0b; border-radius: 12px;
          box-shadow: 0 0 0 4px rgba(245, 158, 11, .28); box-sizing: border-box; pointer-events: none; }`,
    });
    await this.phone.init();
  }

  /**
   * Where [what] is: words on the screen, [words, how to find them], or
   * { all: [...] } — several things side by side, as one.
   */
  async where(what) {
    if (what.all) {
      const at = [];
      for (const one of what.all) at.push(await this.where(one));
      const left = Math.min(...at.map((r) => r.left));
      const top = Math.min(...at.map((r) => r.top));
      return {
        left, top,
        width: Math.max(...at.map((r) => r.left + r.width)) - left,
        height: Math.max(...at.map((r) => r.top + r.height)) - top,
      };
    }
    const [words, how] = Array.isArray(what) ? what : [what, {}];
    return this.phone.waitFor(words, how, 6000);
  }

  /** A height on the screen: a number, or just above or below some words. */
  async height(edge) {
    if (typeof edge === 'number') return edge;
    if (edge.above) return (await this.where(edge.above)).top - (edge.by ?? 10);
    const at = await this.where(edge.below);
    return at.top + at.height + (edge.by ?? 10);
  }

  /**
   * Save the screen from [from] down to [to] as [name], with a ring round
   * each thing in [ring] — what this step says to tap or look at.
   */
  async shot(name, { ring = [], from = 0, to = HEIGHT, settle = 900 } = {}) {
    await sleep(settle);
    const boxes = [];
    if (!opts.plain) for (const what of ring) boxes.push(await this.where(what));
    const top = Math.max(0, Math.round(await this.height(from)));
    const bottom = Math.min(HEIGHT, Math.round(await this.height(to)));
    await this.page.evaluate(([rects, x, y]) => {
      for (const r of rects) {
        const ring = document.createElement('div');
        ring.className = 'guide-ring';
        // Never past the edge of the screen, where the crop would cut it.
        const left = Math.max(r.left - 4, 3);
        const right = Math.min(r.left + r.width + 4, 357);
        Object.assign(ring.style, {
          left: `${x + left}px`, top: `${y + r.top - 3}px`,
          width: `${right - left}px`, height: `${r.height + 6}px`,
        });
        document.body.append(ring);
      }
    }, [boxes, this.phone.offset.x, this.phone.offset.y]);
    await this.save(name, bottom - top, (png) => this.page.screenshot({
      path: png,
      clip: { x: this.phone.offset.x, y: this.phone.offset.y + top, width: WIDTH, height: bottom - top },
    }));
    await this.page.evaluate(() => document.querySelectorAll('.guide-ring').forEach((n) => n.remove()));
  }

  /**
   * A page as a phone's browser shows it, on a screen [tall] high: down to
   * the foot of the first [to].  Of the website it is all that a customer of
   * the shop ever sees.
   */
  async webShot(name, address, { to, tall = HEIGHT }) {
    const context = await this.context.browser().newContext({
      viewport: { width: WIDTH, height: tall }, deviceScaleFactor: 2, isMobile: true, hasTouch: true,
      timezoneId: 'Africa/Addis_Ababa',
    });
    try {
      const page = await context.newPage();
      const url = new URL(address);
      url.searchParams.set('lang', this.language);
      await page.goto(url.href);
      const foot = page.locator(to).first();
      await foot.waitFor({ timeout: 30000 });
      await page.evaluate(() => document.fonts.ready);
      await sleep(600);
      const at = await foot.boundingBox();
      const height = Math.round(at.y + at.height + 12);
      await this.save(name, height, (png) => page.screenshot({
        path: png, fullPage: true, clip: { x: 0, y: 0, width: WIDTH, height },
      }));
    } finally {
      await context.close();
    }
  }

  /** Keep what [take] draws into a file as the picture [name], [height] tall. */
  async save(name, height, take) {
    const dir = path.join(OUT, this.language);
    fs.mkdirSync(dir, { recursive: true });
    const png = path.join(opts.keep ? dir : WORK, `${this.language}-${name}.png`);
    await take(png);
    const file = path.join(dir, `${name}.webp`);
    execFileSync('ffmpeg', ['-y', '-hide_banner', '-loglevel', 'error', '-i', png,
      '-c:v', 'libwebp', '-quality', '82', '-compression_level', '6', file]);
    const hash = crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex').slice(0, 8);
    this.taken[name] = [WIDTH, height, hash];
    process.stdout.write(`  ${this.language} ${name} (${WIDTH}×${height}, ${Math.round(fs.statSync(file).size / 1024)} KB)\n`);
  }

  /**
   * From the tabs, open a line of More — found by the words under its name,
   * since a name like "Sales" is on a tab as well.
   */
  async more(line, wait = 1800) {
    const under = this.t(MORE[line]);
    await this.phone.backToTabs();
    await this.phone.tab(this.t('More'));
    // It stays where the last scene left it: back to the top first.
    for (let i = 0; i < 6 && !(await this.phone.find(this.t('Your shop'), { exact: true })); i++) {
      await this.phone.scroll(-1200, 150);
    }
    await this.phone.reveal(under);
    await this.phone.tap(under, { wait });
  }

  /** A tab with a search box, and nothing in it from an earlier scene. */
  async searchTab(tab, hint) {
    const { phone, t } = this;
    await phone.backToTabs();
    await phone.tab(t(tab));
    // The hint goes once something is typed: then it is the only box there.
    if (await phone.find(t(hint), { input: true })) return;
    const box = await phone.waitFor('', { input: true });
    await phone.tapAt(box.x, box.y, 300);
    await this.page.keyboard.press('Control+A');
    await this.page.keyboard.press('Backspace');
    await sleep(900);
  }

  stock() { return this.searchTab('Stock', 'Search stock'); }

  till() { return this.searchTab('Sales', 'Search or scan a product'); }

  /** Open a product's page through the stock list's search. */
  async product(name) {
    const { phone, t } = this;
    await this.stock();
    await phone.type(t('Search stock'), name, { delay: 15, wait: 900 });
    await phone.tap(name, { wait: 1800 });
  }

  /** Find [name] at the till and tap it. */
  async add(name) {
    const { phone, t } = this;
    await phone.type(t('Search or scan a product'), name, { delay: 15, wait: 900 });
    await phone.tap(name, { wait: 900 });
  }
}

// --------------------------------------------------------------------------
// The scenes: each starts from the tabs and leaves the app usable for the next.
// --------------------------------------------------------------------------

const SCENES = require('./scenes');

/** A picture of a bank slip, as a paying customer would send it. */
async function slip(browser, url, language, file) {
  const [title, ok, from, to, day, when, ref] = NAMES[language].slip;
  const row = (a, b) => `<div style="display:flex;justify-content:space-between;padding:14px 0;border-top:1px solid #e5e7eb"><span style="color:#6b7280">${a}</span><b>${b}</b></div>`;
  await picture(browser, url, `<div id="pic" style="width:420px;padding:34px 30px;background:#fff;font:400 19px Ethiopic,Latin">
    <div style="font:700 22px Ethiopic,Latin;text-align:center">${title}</div>
    <div style="margin:22px auto 10px;width:58px;height:58px;border-radius:50%;background:#16a34a;color:#fff;font:700 36px/58px Latin;text-align:center">✓</div>
    <div style="font:700 32px Latin,Ethiopic;text-align:center">7,500.00</div>
    <div style="color:#16a34a;text-align:center;margin:4px 0 22px">${ok}</div>
    ${row(from, NAMES[language].betelhem)}${row(to, NAMES[language].shopName)}${row(day, when)}${row(ref, 'DL93K2P7QX')}
  </div>`, file);
}

/**
 * A busy shop in [language], as its owner signs in.  When it is [watched]
 * the owner's phone reads the bank's messages, and `phone_key` is that
 * phone's own.
 */
function buildShop(language, files, { watched = false } = {}) {
  const out = execFileSync(path.join(ROOT, '.venv', 'bin', 'python'), [
    path.join(ROOT, 'scripts', 'videos', 'promo_shop.py'), '--seed', '7', '--language', language,
    '--slip', files.slip, '--logo', files.logo, ...(watched ? ['--payment-check'] : []),
  ], {
    cwd: path.join(ROOT, 'backend'),
    encoding: 'utf8',
    // The free months the live server gives, so a picture never says fewer.
    env: { ...process.env, DEFAULT_TRIAL_DAYS: '90' },
  });
  return JSON.parse(out.trim().split('\n').pop());
}

async function main() {
  const { phoneWords } = await import('../../web/scripts/phone-words.mjs');
  const words = phoneWords();
  const languages = opts.language ? [opts.language] : ['am', 'en'];
  const only = opts.only ? opts.only.split(',') : Object.keys(SCENES);
  for (const name of only) if (!SCENES[name]) throw new Error(`No scene called "${name}"`);

  const server = await serve({ appDir: APP, port: PORT, pages: { '/__stage.html': 'stage.html' } });
  const url = `http://127.0.0.1:${PORT}/__stage.html`;
  const browser = await chromium.launch();
  const failed = [];
  const taken = {};
  try {
    const logo = path.join(WORK, 'logo.png');
    const sugar = path.join(WORK, 'sugar.png');
    await picture(browser, url, pictures.logo, logo);
    await picture(browser, url, pictures.sugar, sugar);

    /** One phone, going through [scenes] one after another. */
    const go = async (language, scenes, shop) => {
      const t = (english, values = {}) => {
        const said = language === 'en' ? english.split('|')[0] : words.get(english);
        if (said === undefined) throw new Error(`The app has no Amharic for "${english}"`);
        return said.replace(/\{(\w+)\}/g, (gap, name) => values[name] ?? gap);
      };
      const stage = await openStage(browser, url, { language });
      const camera = new Camera(language, stage, t);
      await camera.bare();
      const files = { sugar, smsLog: SMS_LOG, url, shop, web: WEB, telegram: TELEGRAM };
      if (shop) await signIn(camera, shop);
      for (const name of scenes) {
        try {
          if (shop && !(await camera.phone.find(t('Home'), { exact: true, bottom: true }))) await camera.phone.backToTabs();
          await SCENES[name].take(camera, files);
        } catch (error) {
          failed.push(`${language} ${name}: ${error.message}`);
          await stage.page.screenshot({ path: path.join(WORK, `failed-${language}-${name}.png`) });
          process.stdout.write(`  ! ${language} ${name}: ${error.message} (${WORK}/failed-${language}-${name}.png)\n`);
          if (shop) {
            // A sheet or a dialog may be in the way: start the phone again.
            await stage.context.close();
            await go(language, scenes.slice(scenes.indexOf(name) + 1), shop);
            for (const [key, value] of Object.entries(camera.taken)) (taken[key] ??= {})[language] = value;
            return;
          }
        }
      }
      for (const [key, value] of Object.entries(camera.taken)) (taken[key] ??= {})[language] = value;
      await stage.context.close();
    };

    await Promise.all(languages.map(async (language) => {
      const fresh = only.filter((name) => SCENES[name].newShop);
      const watched = only.filter((name) => SCENES[name].watched);
      const busy = only.filter((name) => !SCENES[name].newShop && !SCENES[name].watched);
      const work = [];
      if (fresh.length) work.push(go(language, fresh, null));
      const receipt = path.join(WORK, `slip-${language}.png`);
      if (watched.length || busy.length) await slip(browser, url, language, receipt);
      if (watched.length) {
        work.push(go(language, watched, buildShop(language, { slip: receipt, logo }, { watched: true })));
      }
      if (busy.length) {
        const shop = buildShop(language, { slip: receipt, logo });
        // Two phones at the counter, so the pictures take half as long.
        const half = Math.ceil(busy.length / 2);
        work.push(go(language, busy.slice(0, half), shop));
        if (busy.length > half) work.push(go(language, busy.slice(half), shop));
      }
      await Promise.all(work);
    }));
  } finally {
    await browser.close();
    server.close();
  }

  if (failed.length) process.stderr.write(`\n${failed.length} scene(s) failed:\n${failed.join('\n')}\n`);
  if (opts.plain) process.exit(failed.length ? 1 : 0);

  // The list the guide reads: each picture's size, so the page does not jump
  // as they load, and a mark of what is in it, so a new one is never hidden
  // behind an old copy the browser kept.
  const list = fs.existsSync(LIST) ? JSON.parse(fs.readFileSync(LIST, 'utf8')) : {};
  for (const [name, sizes] of Object.entries(taken)) list[name] = { ...list[name], ...sizes };
  const sorted = Object.fromEntries(Object.keys(list).sort().map((name) => [name, list[name]]));
  fs.mkdirSync(path.dirname(LIST), { recursive: true });
  fs.writeFileSync(LIST, `${JSON.stringify(sorted, null, 1).replace(/\[\n\s+(\d+),\n\s+(\d+),\n\s+("[0-9a-f]+")\n\s+\]/g, '[$1, $2, $3]')}\n`);
  if (failed.length) process.exit(1);
}

/** Sign in to [shop] and wait for its first page. */
async function signIn({ phone, t }, shop) {
  await phone.type(t('Phone number or email'), shop.phone, { delay: 5 });
  await phone.type(t('Password'), shop.password, { delay: 5 });
  await phone.tap(t('Sign in'), { role: 'button', exact: true, wait: 1500 });
  await phone.waitFor(t('Home'), { exact: true, bottom: true }, 30000);
  await sleep(1500);
}

if (require.main === module) {
  main().catch((error) => {
    process.stderr.write(`${error.stack}\n`);
    process.exit(1);
  });
}
