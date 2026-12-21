#!/usr/bin/env node
/**
 * Short promotional videos, one per feature, recorded on the real phone app
 * in Amharic: a question to open with, a big headline over each moment of
 * the app doing the job, and the name and the free trial to close.
 *
 *   node scripts/videos/promo.js --out-dir promo-videos [--only stock,credit]
 *
 * Each video starts from a fresh, busy shop (promo_shop.py), so none of them
 * depends on what another did.  The shop is made on the server the app is
 * built against — a demo server, never one with real shops on it.
 *
 * Options: --out-dir DIR   --only SLUGS (soon, stock, proforma, sales, credit,
 *          money, close, together, overview — "soon" is the coming-soon video)
 *          --contact "TEXT" (a line under the call to action: a phone number,
 *          a link)   --music FILE (your own track instead of the one made
 *          here)   --silent (no sound)   --app DIR   --port 8090   --work DIR
 *          --dry
 *
 * What it needs is in README.md beside it.
 */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { chromium } = require('playwright');
const {
  ROOT, sleep, options, workDir, serve, Recorder, duration, openStage, picture,
} = require('./lib');
const pictures = require('./pictures');
const { soundtrack, withSound } = require('./soundtrack');

const opts = options(process.argv.slice(2), ['dry', 'silent']);
const OUT_DIR = path.resolve(opts['out-dir'] || 'promo-videos');
const APP_DIR = path.resolve(opts.app || path.join(ROOT, 'mobile', 'build', 'web'));
const PORT = Number(opts.port || 8090);
const WORK = workDir(opts.work);
const DRY = Boolean(opts.dry);
// As long as a new shop's free time on the live server (DEFAULT_TRIAL_DAYS=90).
const OFFER = 'ለ3 ወር በነጻ ይሞክሩ';
const CONTACT = opts.contact || '';
const SILENT = Boolean(opts.silent);
const MUSIC = opts.music ? path.resolve(opts.music) : null;
if (MUSIC && !fs.existsSync(MUSIC)) throw new Error(`No such music file: ${MUSIC}`);
const PYTHON = fs.existsSync(path.join(ROOT, '.venv', 'bin', 'python'))
  ? path.join(ROOT, '.venv', 'bin', 'python')
  : 'python3';

// --------------------------------------------------------------------------
// The shop each video is filmed in, and the receipt its paying customer sent.
// --------------------------------------------------------------------------

/** A plain transfer receipt, as the paying customer's photo of it. */
async function makeSlip(browser, file) {
  const page = await browser.newPage({ viewport: { width: 420, height: 560 }, deviceScaleFactor: 2 });
  await page.goto(`http://127.0.0.1:${PORT}/__promo.html`);
  await page.evaluate(() => {
    document.body.innerHTML = `
      <div id="slip" style="width:380px;margin:20px;background:#fff;border-radius:18px;padding:26px 24px;
        font-family:Ethiopic,Latin;color:#1f2a29;box-shadow:0 2px 10px rgba(0,0,0,.15)">
        <div style="font:700 22px Ethiopic,Latin;text-align:center">የገንዘብ ማስተላለፊያ ደረሰኝ</div>
        <div style="margin:16px auto;width:64px;height:64px;border-radius:50%;background:#16a34a;color:#fff;
          font:700 38px/64px Latin;text-align:center">✓</div>
        <div style="font:700 30px Latin;text-align:center">7,500.00 ብር</div>
        <div style="text-align:center;color:#16a34a;font:700 18px Ethiopic;margin-bottom:18px">ተሳክቷል</div>
        ${[['ከ', 'ቤተልሔም ካሳ'], ['ለ', 'አበባ ጅምላና ችርቻሮ'], ['ቀን', 'ዛሬ፣ ጠዋት 4:20'], ['መለያ ቁጥር', 'DL93K2P7QX']]
          .map(([k, v]) => `<div style="display:flex;justify-content:space-between;border-top:1px solid #e5e7eb;
            padding:10px 0;font:400 18px Ethiopic,Latin"><span style="color:#6b7280">${k}</span><b>${v}</b></div>`)
          .join('')}
      </div>`;
    document.body.style.background = '#e9eef0';
  });
  await page.evaluate(() => document.fonts.ready);
  await page.locator('#slip').screenshot({ path: file });
  await page.close();
}

/** A new copy of the promo shop; how to sign in as its owner. */
function newShop(slip, logo) {
  const out = execFileSync(PYTHON, [
    path.join(__dirname, 'promo_shop.py'), '--seed', '7', '--slip', slip, '--logo', logo,
  ], {
    cwd: path.join(ROOT, 'backend'),
    encoding: 'utf8',
  });
  return JSON.parse(out.trim().split('\n').pop());
}

/** The pictures the films use: the shop's logo and a product's photo. */
const LOGO = () => path.join(WORK, 'logo.png');
const SUGAR = () => path.join(WORK, 'sugar.png');

// --------------------------------------------------------------------------
// The stories.  Headlines are short, in everyday Amharic, and say what the
// shop owner gets; *starred* words are picked out in amber.
// --------------------------------------------------------------------------

/** The stage's cards and headlines; [phone] keeps the moments the music marks. */
function director(page, phone) {
  const pause = (ms) => sleep(DRY ? Math.min(ms, 120) : ms);
  return {
    pause,
    async hook(question, sub, ms = 3000) {
      await page.evaluate(([q, s]) => window.stage.hook(q, s), [question, sub]);
      await pause(ms);
      await page.evaluate(() => window.stage.cardOff());
      // The app comes into view: the beat comes in.
      phone.cue('drop');
      await pause(500);
    },
    pill: (text) => page.evaluate((t) => window.stage.pill(t), text),
    /** A headline, held for [ms] before whatever comes next. */
    async say(text, ms = 900) {
      await page.evaluate((t) => window.stage.headline(t), text);
      await pause(ms);
    },
    async list(title, items, ms = 6000) {
      await page.evaluate(([t, i]) => window.stage.list(t, i), [title, items]);
      // A note as each item comes in: the first at 0.35 s, then every 0.45 s.
      const now = Date.now() / 1000;
      items.forEach((_, i) => phone.cue('tick', now + 0.45 + i * 0.45));
      await pause(ms);
    },
    /** A question that fills the screen, cut in on a hit. */
    async flash(text, ms = 1300) {
      await page.evaluate((t) => window.stage.flash(t), text);
      phone.cue('hit');
      await pause(ms);
    },
    /** Off the cards and into the app: the beat comes in. */
    async reveal() {
      await page.evaluate(() => window.stage.cardOff());
      phone.cue('drop');
    },
    /** The coming-soon card, on the last chord. */
    async soon(tagline, note, ms = 5800) {
      await page.evaluate(([t, n, c]) => window.stage.soon(t, n, c), [tagline, note, CONTACT]);
      phone.cue('end', Date.now() / 1000 + 0.12);
      await pause(ms);
    },
    async cta(tagline, ms = 4800) {
      await page.evaluate(([t, o, c]) => window.stage.cta(t, o, c), [tagline, OFFER, CONTACT]);
      // The last chord, as the card has faded in far enough to be seen.
      phone.cue('end', Date.now() / 1000 + 0.12);
      await pause(ms);
    },
  };
}

const STORIES = {
  /** Coming soon: the questions, the app in glimpses, and "soon". */
  async soon(phone, d) {
    await d.flash('ዕቃዎ *ሳያውቁት* ያልቃል?');
    await d.flash('*ፕሮፎርማ* ማዘጋጀት አሰልችቶዎታል?');
    await d.flash('*ዱቤ* ይረሳብዎታል?');
    await d.flash('ማታ *ገንዘቡ* አይገጥምም?');
    await d.flash('*ማን ምን* እንደሸጠ አያውቁም?');
    await d.flash('ይህ ሁሉ *ሊያበቃ* ነው።', 1700);
    await d.reveal();
    await d.pill('በቅርቡ');
    await d.say('ሽያጭ፣ ትርፍና ዱቤ — *በአንድ ገጽ*', 1700);
    await d.say('በሰከንዶች *ይሽጡ*', 150);
    await phone.tab('ሽያጭ');
    await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ውሃ', { delay: 50, wait: 500 });
    await phone.tap('ውሃ 1 ሊትር', { wait: 500 });
    await phone.plus('ውሃ 1 ሊትር');
    await d.say('ክምችት *በየቅርንጫፉ*', 150);
    await phone.tab('ክምችት');
    await d.say('*ፕሮፎርማ* ይላኩ፣ ኦንላይን ይሽጡ', 150);
    await phone.tab('ሱቅ');
    await d.say('*ዱቤ* አይጠፋብዎትም', 150);
    await phone.tab('መነሻ');
    await phone.reveal('ደንበኞች ያለባቸው');
    await d.pause(1100);
    await d.say('የቀኑ ገንዘብ *በመሳቢያው* ልክ', 150);
    await phone.tab('ተጨማሪ');
    await phone.reveal('የቀኑ መዝጊያ');
    await phone.tap('የቀኑ መዝጊያ', { wait: 1500 });
    await d.soon('ሱቅዎን *በስልክዎ* ያስተዳድሩ', 'ለኢትዮጵያ ሱቆች የተሠራ');
  },

  async stock(phone, d) {
    await d.hook('ዕቃዎ *ሊያልቅ* ነው?', 'ሱቄ አስቀድሞ ይነግርዎታል።');
    await d.pill('ክምችት');
    await d.say('እያንዳንዱ ዕቃ *ስንት እንደቀረ* በቅጽበት', 400);
    await phone.tab('ክምችት');
    await d.pause(1600);
    await phone.scroll(300);
    await d.pause(900);
    await phone.scroll(-300);
    await d.say('ሊያልቅ ሲል *አስቀድሞ* ያስጠነቅቃል', 700);
    await phone.tap('መሞላት ያለባቸው', { wait: 2600 });
    await d.say('*በየቅርንጫፉ* ስንት እንዳለ ያያሉ', 700);
    await phone.tap('ስኳር 50 ኪሎ', { wait: 2800 });
    await d.say('*ፎቶ* ያክሉ — በኦንላይን ሱቅዎ ይታያል', 300);
    await phone.reveal('ከፎቶዎችዎ');
    await phone.chooseFile('ከፎቶዎችዎ', SUGAR(), { wait: 2800 });
    await d.say('የገባውም የወጣውም *ሁሉ* ይመዘገባል', 600);
    await phone.reveal('ምን እንደደረሰበት');
    await d.pause(2400);
    await phone.backToTabs();
    await d.say('ቅርንጫፎች ዕቃ *ይጠያየቃሉ*', 700);
    await phone.tap('ክምችት ይመዝግቡ', { wait: 1600 });
    await d.pause(900);
    await phone.tap('በቅርንጫፎች መካከል ማዘዋወር', { wait: 2400 });
    await d.say('እርስዎ *በአንድ ንክኪ* ይፈቅዳሉ', 800);
    await phone.tap('ይፍቀዱ', { role: 'button', exact: true, wait: 1400 });
    await phone.tap('ይፈቀድ', { role: 'button', exact: true, wait: 2400 });
    await d.cta('ክምችትዎ *በእጅዎ*');
  },

  async proforma(phone, d) {
    await d.hook('ደንበኛ *ዋጋ* ጠየቀዎት?', 'ፕሮፎርማውን በደቂቃ ይላኩ።');
    await d.pill('ፕሮፎርማ');
    await d.say('የዋጋ ጥያቄዎች *ከኦንላይን ሱቅዎ* ይመጣሉ', 2600);
    await phone.tab('ሱቅ');
    await d.say('እያንዳንዱ ትዕዛዝ *ቀጥሎ ምን* እንደሚጠብቅ ይነግርዎታል', 2800);
    await phone.tap('ዳና ሆቴል', { wait: 2400 });
    await d.say('ዋጋው ከዕቃ ዝርዝርዎ *ራሱ* ይሞላል', 2600);
    await phone.reveal('ዋጋዎቹን አረጋግጠው ይላኩ', { role: 'button' });
    await d.say('አረጋግጠው ይላኩ — *ፕሮፎርማው* ደረሰ', 600);
    await phone.tap('ዋጋዎቹን አረጋግጠው ይላኩ', { role: 'button', wait: 2600 });
    await phone.reveal('ቴሌግራም');
    await d.say('ሊንኩን *በቴሌግራም* ያጋሩ', 500);
    await phone.point('ቴሌግራም', { wait: 2000 });
    await phone.back();
    await d.say('ደንበኛው የላከውን *የክፍያ ደረሰኝ* ያያሉ', 500);
    await phone.tap('ቤተልሔም ካሳ', { wait: 2200 });
    await phone.reveal('ደረሰኙን ይመልከቱ');
    await phone.tap('ደረሰኙን ይመልከቱ', { wait: 3200 });
    await phone.tap('ይዝጉ', { role: 'button', exact: true, wait: 1200 });
    await d.say('ገንዘቡ ደርሷል? *በአንድ ንክኪ* ሽያጭ ያድርጉት', 600);
    await phone.tap('ደርሷል', { role: 'button', exact: true, wait: 1400 });
    await phone.tap('አዎ', { role: 'button', exact: true, wait: 2200 });
    await phone.reveal('ወደ ሽያጭ ይቀይሩት', { role: 'button' });
    await phone.tap('ወደ ሽያጭ ይቀይሩት', { role: 'button', wait: 1800 });
    await phone.tap('ይሽጡት', { role: 'button', wait: 2600 });
    await d.say('ክምችቱም *ራሱ* ይቀንሳል', 2600);
    await d.cta('ፕሮፎርማ፣ ኦንላይን ሱቅ፣ *ሽያጭ*');
  },

  async sales(phone, d) {
    await d.hook('ሱቁ ውስጥ *ባይኖሩም*', 'ሽያጩን ከስልክዎ ይቆጣጠሩ።');
    await d.pill('የሽያጭ ቁጥጥር');
    await d.say('የዛሬ ሽያጭና *ትርፍ*፣ ከየትም ሆነው', 3000);
    await d.say('እያንዳንዱ ሽያጭ — *ማን እንደሸጠው* ጭምር', 500);
    await phone.tap('የዛሬ ሽያጭ', { wait: 2600 });
    await phone.scroll(260);
    await d.pause(1200);
    await d.say('*ደረሰኙ* ሁልጊዜ በስልክዎ', 400);
    await phone.tap('ሄለን ግርማ', { wait: 3200 });
    await phone.backToTabs();
    await d.say('ሽያጭና ትርፍ — *በቀን፣ በሳምንት፣ በወር*', 500);
    await phone.tab('ተጨማሪ');
    await phone.reveal('ሪፖርቶች');
    await phone.tap('ሪፖርቶች', { wait: 2000 });
    await phone.tap('ይህ ወር', { wait: 2600 });
    await d.say('*በብዛት የሚሸጠውን* ዕቃ ይወቁ', 300);
    await phone.reveal('በብዛት የተሸጡ');
    // The heading and the goods under it, clear of the screen's foot.
    await phone.scroll(800);
    await d.pause(3000);
    await phone.backToTabs();
    await d.say('ሰራተኛ የሚያየውንና የሚሠራውን *እርስዎ* ይወስናሉ', 400);
    await phone.reveal('ሰራተኞች');
    await phone.tap('ሰራተኞች', { wait: 3200 });
    await d.cta('ሽያጭዎ *በቁጥጥርዎ*');
  },

  async credit(phone, d) {
    await d.hook('ማን ምን ያህል *ዕዳ* አለበት?', 'ሱቄ ያስታውሰዎታል።');
    await d.pill('ዱቤ');
    await phone.reveal('ደንበኞች ያለባቸው');
    await d.say('ዱቤ፣ ጊዜው ያለፈና የሚከፈለው — *በአንድ ገጽ*', 3000);
    await d.say('ጊዜው ያለፈበትን *ለይቶ* ያሳያል', 400);
    await phone.tap('ደንበኞች ያለባቸው', { wait: 2200 });
    await phone.tap('ጊዜው ያለፈ', { exact: true, wait: 2400 });
    await d.say('*በአንድ ንክኪ* ይደውሉላቸው', 400);
    await phone.tap('ዮናስ አለሙ', { wait: 2400 });
    // The call button is the customer's number itself.
    await phone.point('+251', { role: 'button', wait: 1800 });
    await d.say('ሲከፍሉ ይመዝግቡ — *ቀሪው* ራሱ ይሰላል', 500);
    await phone.tap('ክፍያ ይቀበሉ', { role: 'button', wait: 1400 });
    await phone.type('ምን ያህል', '5000', { delay: 60, wait: 700 });
    await phone.tap('5,000.00 ብር ይቀበሉ', { role: 'button', wait: 2800 });
    await phone.backToTabs();
    await phone.reveal('ለአቅራቢዎች ያለብዎ');
    // The amount sits under the label: bring the whole card clear of the tabs.
    await phone.scroll(140);
    await d.say('ለአቅራቢዎች ያለብዎትንም *አይረሱም*', 2800);
    await d.cta('ዱቤዎ *አይጠፋብዎትም*');
  },

  /** Purchases and expenses: where the money goes. */
  async money(phone, d) {
    await d.hook('ገንዘብዎ *የት* እንደሚሄድ ያውቃሉ?', 'ሱቄ ይመዘግብልዎታል።');
    await d.pill('ግዢና ወጪ');
    await d.say('ዕቃ ሲገዙ — ክምችቱ *ራሱ* ይጨምራል', 400);
    await phone.tab('ተጨማሪ');
    await phone.reveal('ግዢዎች');
    await phone.tap('ግዢዎች', { wait: 1600 });
    await phone.tap('አዲስ ግዢ', { wait: 2000 });
    await phone.type('ምን ገባ?', 'ስኳር', { delay: 60, wait: 900 });
    await phone.tap('ስኳር 50 ኪሎ', { wait: 1200 });
    await phone.type('ስንት', '10', { delay: 70 });
    await phone.type('የአንዱ ዋጋ', '4100', { delay: 60 });
    await phone.reveal('ከማን እንደመጣ');
    await phone.tap('ከማን እንደመጣ', { wait: 1200 });
    await phone.tap('ሀይላንድ እህል አቅራቢ', { wait: 1400 });
    await phone.reveal('ወደ መደርደሪያ ይጨምሩ', { role: 'button' });
    await phone.tap('ወደ መደርደሪያ ይጨምሩ', { role: 'button', wait: 1500 });
    await d.say('ከማስቀመጥዎ በፊት *አንዴ* ያያሉ', 300);
    await d.pause(1200);
    await phone.tap('ይጨመር', { role: 'button', exact: true, wait: 2200 });
    await d.say('እያንዳንዱ ግዢ *በቁጥሩ* ይገኛል', 2600);
    // "Saved" sits along the foot for four seconds; a dry run is quicker.
    if (DRY) await sleep(3000);
    await phone.backToTabs();
    await d.say('ኪራይ፣ ደመወዝ፣ ትራንስፖርት — *ሁሉም* ይመዘገባል', 400);
    await phone.reveal('ወጪዎች');
    await phone.tap('ወጪዎች', { wait: 1600 });
    await phone.tap('ወጪ ይመዝግቡ', { wait: 1800 });
    await phone.tap('ሻይና ምግብ', { wait: 600 });
    await phone.type('ምን ያህል?', '120', { delay: 70 });
    await phone.reveal('ወጪውን ያስቀምጡ', { role: 'button' });
    await phone.tap('ወጪውን ያስቀምጡ', { role: 'button', wait: 2400 });
    await d.say('ገንዘቡ *የት እንደሄደ* በአንድ ገጽ', 400);
    if (DRY) await sleep(3000);
    await phone.reveal('ገንዘቡ የት ሄደ');
    await phone.scroll(240);
    await d.pause(2400);
    await phone.backToTabs();
    await d.say('ትርፍዎን *ከወጪ በኋላ* ይወቁ', 400);
    await phone.reveal('ሪፖርቶች');
    await phone.tap('ሪፖርቶች', { wait: 1800 });
    await phone.tap('ይህ ወር', { wait: 2200 });
    await phone.reveal('ከወጪ በኋላ ያለ ትርፍ');
    await d.pause(2600);
    await d.cta('ገንዘብዎ *በቁጥጥርዎ*');
  },

  /** The end of the day: the money by each way, and the drawer counted. */
  async close(phone, d) {
    await d.hook('ማታ *ገንዘቡ* አይገጥምም?', 'ሱቄ ስንት መኖር እንዳለበት ይነግርዎታል።');
    await d.pill('የቀኑ መዝጊያ');
    await d.say('የዛሬ ገንዘብ — *በየመክፈያው* መንገድ', 400);
    await phone.tab('ተጨማሪ');
    await phone.reveal('የቀኑ መዝጊያ');
    await phone.tap('የቀኑ መዝጊያ', { wait: 3000 });
    await d.say('በመሳቢያው *መኖር ያለበት* ራሱ ይሰላል', 300);
    await phone.reveal('ጠዋት በመሳቢያው የነበረ', { input: true });
    await phone.type('ጠዋት በመሳቢያው የነበረ', '1000', { delay: 80, wait: 1400 });
    const expected = Number((await phone.figureAfter('በመሳቢያው መኖር ያለበት')).replace(/,/g, ''));
    await d.say('ቆጥረው ያስገቡ — *ልዩነቱን* ወዲያው ያያሉ', 300);
    await phone.type('አሁን የተቆጠረ', (expected - 100).toFixed(2), { delay: 70, wait: 700 });
    await phone.reveal('ቆጠራውን ያስቀምጡ', { role: 'button' });
    await phone.tap('ቆጠራውን ያስቀምጡ', { role: 'button', wait: 2200 });
    await phone.reveal('ጎድሏል');
    await d.pause(2600);
    await d.cta('ቀኑን *በእርግጠኝነት* ይዝጉ');
  },

  /** What goes with what: suggested at the till, the owner's picks first. */
  async together(phone, d) {
    await d.hook('ደንበኛዎ *ሌላም* ይፈልግ ነበር?', 'ሱቄ አብሮ የሚሄደውን ያስታውስዎታል።');
    await d.pill('አብረው የሚሄዱ');
    await d.say('በሱቅ መረጃ *አንዴ* ያብሩት', 400);
    await phone.tab('ተጨማሪ');
    await phone.reveal('የሱቅ መረጃ');
    await phone.tap('የሱቅ መረጃ', { wait: 2200 });
    await phone.reveal('አብረው የሚሄዱ ዕቃዎችን በሽያጭ ገጹ ያሳዩ');
    await phone.tap('አብረው የሚሄዱ ዕቃዎችን በሽያጭ ገጹ ያሳዩ', { wait: 900 });
    await phone.reveal('ያስቀምጡ', { role: 'button', exact: true });
    await phone.tap('ያስቀምጡ', { role: 'button', exact: true, wait: 2800 });
    await phone.backToTabs();
    await d.say('ዕቃ ሲጨምሩ — *አብሮ የሚሄደው* ይታያል', 400);
    await phone.tab('ሽያጭ');
    await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ጤፍ', { delay: 60, wait: 900 });
    await phone.tap('ጤፍ ዱቄት 25 ኪሎ', { wait: 2200 });
    await d.say('*በአንድ ንክኪ* ይጨምሩ', 600);
    await phone.tap('የሱፍ ዘይት 5 ሊትር', { wait: 2200 });
    await d.say('እርስዎ *የመረጡት* ቀድሞ ይመጣል', 300);
    await phone.tab('ክምችት');
    await phone.type('ክምችት ይፈልጉ', 'ጤፍ', { delay: 60, wait: 1000 });
    await phone.tap('ጤፍ ዱቄት 25 ኪሎ', { wait: 2200 });
    await phone.tap('ስሙን፣ መለኪያውን ወይም ዓይነቱን ይቀይሩ', { wait: 2000 });
    if (await phone.find('ተጨማሪ ዝርዝር')) await phone.tap('ተጨማሪ ዝርዝር', { wait: 1200 });
    await phone.reveal('ከዚህ ዕቃ ጋር የሚታዩ');
    // On to the last of the three, so all of them are in sight.
    await phone.reveal('ሽሮ 1 ኪሎ');
    await d.pause(2800);
    await d.cta('ሽያጭዎን *ያሳድጉ*');
  },

  async overview(phone, d) {
    await d.hook('ሱቅዎ *በኪስዎ*', 'ሱቄ — ለኢትዮጵያ ሱቆች የተሠራ');
    await d.say('ሽያጭ፣ ትርፍና ዱቤ — *በአንድ ገጽ*', 2800);
    await d.say('በሰከንዶች ይሽጡ — *ኢንተርኔት ባይኖርም*', 300);
    await phone.tab('ሽያጭ');
    await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ውሃ', { delay: 60, wait: 900 });
    await phone.tap('ውሃ 1 ሊትር', { wait: 900 });
    await phone.plus('ውሃ 1 ሊትር');
    await phone.plus('ውሃ 1 ሊትር');
    await d.say('በጥሬ፣ በቴሌብር — *ወይም በሁለቱም*', 200);
    await phone.tap('ክፍያውን ይከፋፍሉ', { wait: 900 });
    await phone.type('የተቀበሉት', '20', { delay: 60, wait: 900 });
    await phone.tap('ሽያጩን ይጨርሱ', { role: 'button', wait: 2000 });
    await d.say('ክምችትዎ *በየቅርንጫፉ*', 300);
    await phone.tab('ክምችት');
    await d.pause(2200);
    await d.say('*ፕሮፎርማ* ይላኩ፣ ኦንላይን ይሽጡ', 300);
    await phone.tab('ሱቅ');
    await d.pause(2400);
    await d.say('*ዱቤ* አይጠፋብዎትም', 300);
    await phone.tab('መነሻ');
    await phone.reveal('ደንበኞች ያለባቸው');
    await d.pause(2200);
    await d.list('አንድ መተግበሪያ፣ *ሁሉም ነገር*', [
      'ሽያጭና ደረሰኝ',
      'ክምችትና ግዢ በየቅርንጫፉ',
      'ፕሮፎርማና ኦንላይን ሱቅ',
      'ዱቤና ክፍያ',
      'ወጪና የቀኑ መዝጊያ',
      'ሰራተኞችና ፈቃዶቻቸው',
      'በአማርኛና በኢትዮጵያ ቀን አቆጣጠር',
    ], 6600);
    await d.cta('ሱቅዎን *በስልክዎ* ያስተዳድሩ');
  },
};

const TITLES = {
  soon: 'ሱቄ — በቅርቡ',
  stock: 'ሱቄ — ክምችት',
  proforma: 'ሱቄ — ፕሮፎርማ',
  sales: 'ሱቄ — የሽያጭ ቁጥጥር',
  credit: 'ሱቄ — ዱቤ',
  money: 'ሱቄ — ግዢና ወጪ',
  close: 'ሱቄ — የቀኑ መዝጊያ',
  together: 'ሱቄ — አብረው የሚሄዱ',
  overview: 'ሱቄ',
};

// --------------------------------------------------------------------------

async function film(browser, slug, slip) {
  const shop = newShop(slip, LOGO());
  const { context, page, phone, errors } = await openStage(
    browser, `http://127.0.0.1:${PORT}/__promo.html`, { dry: DRY },
  );
  // Signing in is not part of the film.
  await phone.waitFor('ይግቡ', { role: 'button', exact: true }, 30000);
  await phone.type('ስልክ ቁጥር ወይም ኢሜይል', shop.phone, { delay: 0 });
  await phone.type('የይለፍ ቃል', shop.password, { delay: 0 });
  await phone.tap('ይግቡ', { role: 'button', exact: true, wait: 1000 });
  await phone.waitFor('የዛሬ ሽያጭ', {}, 30000);
  await sleep(2500);

  const rec = new Recorder(page, path.join(WORK, slug));
  const d = director(page, phone);
  let failed = null;
  try {
    // The opening card goes up before the first frame is kept.
    if (!DRY) await rec.start();
    await STORIES[slug](phone, d);
  } catch (error) {
    failed = error;
    await page.screenshot({ path: path.join(WORK, `${slug}-failed.png`) });
    console.error(`${slug}: stopped: ${error.message}`);
    console.error(`On the phone's screen:\n  ${(await phone.texts()).join('\n  ')}`);
  }
  if (!DRY) await rec.stop();
  await context.close();
  if (errors.length) console.error(`${slug}: page errors:`, errors.slice(0, 5));
  if (failed) return false;
  if (DRY) {
    console.log(`${slug}: every step worked`);
    return true;
  }
  const out = path.join(OUT_DIR, slug === 'soon' ? 'suqe-coming-soon.mp4' : `suqe-promo-${slug}.mp4`);
  if (SILENT) {
    rec.encode(out, TITLES[slug]);
  } else {
    const silent = path.join(WORK, `${slug}-silent.mp4`);
    rec.encode(silent, TITLES[slug]);
    const length = duration(silent);
    const cues = phone.cues
      .map((c) => ({ kind: c.kind, t: c.t - rec.t0 }))
      .filter((c) => c.t >= 0 && c.t <= length);
    const wav = path.join(WORK, `${slug}.wav`);
    fs.writeFileSync(path.join(WORK, `${slug}-cues.json`), JSON.stringify(cues, null, 1));
    const made = soundtrack({
      length, cues, out: wav, music: MUSIC,
      style: slug === 'soon' ? 'teaser' : 'promo',
      seed: [...slug].reduce((a, c) => a * 31 + c.charCodeAt(0), 7),
    });
    withSound(silent, wav, out);
    const taps = cues.filter((c) => c.kind === 'tap').length;
    console.log(`${slug}: ${MUSIC ? `music from ${path.basename(MUSIC)}` : `music at ${made.bpm} bpm, ${made.bars} bars`}, ${taps} taps`);
  }
  console.log(`Wrote ${out}`);
  return true;
}

async function main() {
  const only = opts.only ? opts.only.split(',').map((s) => s.trim()) : Object.keys(STORIES);
  for (const slug of only) {
    if (!STORIES[slug]) throw new Error(`No promo called "${slug}": ${Object.keys(STORIES).join(', ')}`);
  }
  fs.mkdirSync(WORK, { recursive: true });
  fs.mkdirSync(OUT_DIR, { recursive: true });
  const server = await serve({ appDir: APP_DIR, port: PORT, pages: { '/__promo.html': 'promo-stage.html' } });
  const browser = await chromium.launch({ args: ['--no-sandbox'] });
  const slip = path.join(WORK, 'slip.png');
  await makeSlip(browser, slip);
  const stage = `http://127.0.0.1:${PORT}/__promo.html`;
  await picture(browser, stage, pictures.logo, LOGO());
  await picture(browser, stage, pictures.sugar, SUGAR());

  let ok = true;
  for (const slug of only) ok = (await film(browser, slug, slip)) && ok;
  await browser.close();
  server.close();
  if (!opts.work) fs.rmSync(WORK, { recursive: true, force: true });
  if (!ok) process.exit(1);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
