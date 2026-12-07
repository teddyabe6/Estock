#!/usr/bin/env node
/**
 * The how-to-use video: the phone app used the way a shop owner would use
 * it on their first day, in Amharic, with a short caption for every step.
 *
 *   node scripts/videos/how-to.js --out suqe-how-to-use.mp4
 *
 * It opens a new shop, adds goods and a customer, sells for cash and on
 * credit, takes a credit payment, prepares a proforma, looks at the stock
 * and adds a worker —
 * on the real app against a real server, so the video shows what the app
 * does today.  Chapters are written into the MP4, and each chapter is also
 * saved as a short clip of its own (--no-clips to skip).
 *
 * It has sound: a calm piece of music made for it (soundtrack.js), a chime
 * as each chapter begins, and a click wherever the finger taps.
 *
 * Options: --out FILE   --app DIR (default mobile/build/web)   --port 8090
 *          --work DIR (frames; default a temporary folder)   --no-clips
 *          --music FILE (your own track instead)   --silent (no sound)
 *          --dry (no recording, short pauses: to check every step works)
 *
 * What it needs is in README.md beside it.
 */

const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const {
  ROOT, sleep, options, workDir, serve, Recorder, cut, duration, openStage, phoneNumber,
} = require('./lib');
const { soundtrack, withSound } = require('./soundtrack');

const opts = options(process.argv.slice(2), ['dry', 'no-clips', 'silent']);
const OUT = path.resolve(opts.out || 'suqe-how-to-use.mp4');
const APP_DIR = path.resolve(opts.app || path.join(ROOT, 'mobile', 'build', 'web'));
const PORT = Number(opts.port || 8090);
const WORK = workDir(opts.work);
const DRY = Boolean(opts.dry);
const SILENT = Boolean(opts.silent);
const MUSIC = opts.music ? path.resolve(opts.music) : null;
if (MUSIC && !fs.existsSync(MUSIC)) throw new Error(`No such music file: ${MUSIC}`);

// --------------------------------------------------------------------------
// The story.  Captions follow the app's own rule for Amharic: short, every
// day words, and what to do next.
// --------------------------------------------------------------------------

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
    logo: 'ሱቄ',
    latin: 'SUQE',
    big: 'ሱቅዎን በስልክዎ ያስተዳድሩ',
    small: 'እንዴት እንደሚጠቀሙበት የሚያሳይ አጭር መመሪያ',
  }));
  rec.mark('ሱቄ', 'intro');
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

  // 7. Preparing a proforma.
  await chapter(7, 'ፕሮፎርማ ማዘጋጀት', 'proforma');
  await say('ደንበኛ ዋጋ ሲጠይቅ ፕሮፎርማ ያዘጋጁ። «ሱቅ»ን ይንኩ።', 2800);
  await phone.tab('ሱቅ');
  await phone.reveal('አዲስ ፕሮፎርማ', { role: 'button' });
  await say('«አዲስ ፕሮፎርማ»ን ይንኩ።', 1800);
  await phone.tap('አዲስ ፕሮፎርማ', { role: 'button', wait: 2000 });
  await say('ለማን እንደሆነ ይምረጡ።', 1800);
  await phone.tap('ደንበኛውን ይምረጡ', { wait: 1800 });
  await phone.tap('ሀና ተስፋዬ', { wait: 1500 });
  await say('የሚፈልጉትን ዕቃ ፈልገው ይንኩ።', 2200);
  await phone.type('ዕቃ ይፈልጉ', 'ውሃ', { wait: 1200 });
  await phone.tap(item, { wait: 1300 });
  await say('ብዛቱን ለመቀየር መስመሩን ይንኩ።', 2000);
  await phone.tap(item, { wait: 1500 });
  await phone.type('ስንት?', '24', { wait: 700 });
  await phone.tap('ያስቀምጡ', { role: 'button', exact: true, wait: 1800 });
  await say('«ፕሮፎርማውን ያዘጋጁ»ን ይንኩ።', 1800);
  await phone.tap('ፕሮፎርማውን ያዘጋጁ', { role: 'button', wait: 2800 });
  await say('ዋጋውን ማየትም መቀየርም ይችላሉ። ከዚያ ይላኩ።', 2600);
  await phone.reveal('ዋጋዎቹን አረጋግጠው ይላኩ', { role: 'button' });
  await phone.tap('ዋጋዎቹን አረጋግጠው ይላኩ', { role: 'button', wait: 2600 });
  await phone.reveal('ቴሌግራም');
  await say('ሊንኩን በቴሌግራም ይላኩ። ደንበኛው አይቶ ማተም ይችላል።', 2800);
  await phone.point('ቴሌግራም', { wait: 1800 });
  await say('ሲከፍሉ «ወደ ሽያጭ ይቀይሩት»ን ይንኩ።', 2400);
  await phone.reveal('ወደ ሽያጭ ይቀይሩት', { role: 'button' });
  await phone.point('ወደ ሽያጭ ይቀይሩት', { role: 'button', wait: 2200 });
  await phone.backToTabs();

  // 8. Stock.
  await chapter(8, 'ክምችት', 'stock');
  await phone.tab('ክምችት');
  await say('«ክምችት» ላይ ስንት እንደቀረ ያያሉ።', 3600);
  await say('ዕቃውን ሲነኩ ምን እንደደረሰበት ያያሉ።', 2200);
  await phone.tap(item, { wait: 2500 });
  await sleep(DRY ? 100 : 3000);
  await phone.backToTabs();

  // 9. Adding a worker.
  await chapter(9, 'ሰራተኛ መጨመር', 'add-a-worker');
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
    logo: 'ሱቄ',
    latin: 'SUQE',
    big: 'መልካም ሽያጭ!',
    small: 'እርዳታ ሲፈልጉ «?» ምልክቱን ይንኩ።\nመመሪያው «ተጨማሪ» ውስጥ «ለመጀመር» ላይ አለ።',
  }));
  rec.mark('ሱቄ', 'outro');
  await sleep(DRY ? 200 : 5200);
}

// --------------------------------------------------------------------------

async function main() {
  fs.mkdirSync(WORK, { recursive: true });
  const server = await serve({ appDir: APP_DIR, port: PORT, pages: { '/__stage.html': 'stage.html' } });
  const browser = await chromium.launch({ args: ['--no-sandbox'] });
  const { page, phone, errors } = await openStage(
    browser, `http://127.0.0.1:${PORT}/__stage.html`, { dry: DRY },
  );
  await phone.waitFor('አዲስ ሱቅ ይክፈቱ', { role: 'button' }, 30000);

  const rec = new Recorder(page, WORK);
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

  const silent = SILENT ? OUT : path.join(WORK, 'silent.mp4');
  const chapters = rec.encode(silent, 'ሱቄ — እንዴት እንደሚጠቀሙበት');
  if (!SILENT) {
    // The music starts with the first chapter, chimes at each one, and
    // ends on the closing card; the taps and keys are the phone's own.
    const length = duration(silent);
    const cues = phone.cues
      .map((c) => ({ kind: c.kind, t: c.t - rec.t0 }))
      .filter((c) => c.t >= 0 && c.t <= length);
    const first = chapters.find((c) => c.slug !== 'intro');
    if (first) cues.push({ kind: 'drop', t: first.start });
    for (const chapter of chapters) {
      if (chapter.slug === 'outro') cues.push({ kind: 'end', t: chapter.start + 0.12 });
      else if (chapter.slug !== 'intro') cues.push({ kind: 'chapter', t: chapter.start });
    }
    const wav = path.join(WORK, 'sound.wav');
    fs.writeFileSync(path.join(WORK, 'cues.json'), JSON.stringify(cues, null, 1));
    const made = soundtrack({ length, cues, out: wav, music: MUSIC, style: 'calm', seed: 11 });
    withSound(silent, wav, OUT);
    const taps = cues.filter((c) => c.kind === 'tap').length;
    console.log(MUSIC ? `Music from ${path.basename(MUSIC)}, ${taps} taps` : `Music at ${made.bpm} bpm, ${made.bars} bars, ${taps} taps`);
  }
  console.log(`Wrote ${OUT}`);
  for (const chapter of chapters) {
    const at = new Date(chapter.start * 1000).toISOString().slice(14, 19);
    console.log(`  ${at}  ${chapter.title}`);
  }
  if (!opts['no-clips']) {
    const base = OUT.replace(/\.mp4$/i, '');
    for (const [i, chapter] of chapters.entries()) {
      if (chapter.slug === 'intro' || chapter.slug === 'outro') continue;
      const clip = `${base}-${String(i).padStart(2, '0')}-${chapter.slug}.mp4`;
      cut(OUT, chapter.start, chapter.end, clip);
      console.log(`Wrote ${clip}`);
    }
  }
  if (!opts.work) fs.rmSync(WORK, { recursive: true, force: true });
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
