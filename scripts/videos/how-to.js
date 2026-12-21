#!/usr/bin/env node
/**
 * The how-to-use video: the phone app used the way a shop owner would use
 * it on their first day, in Amharic, with a short caption for every step.
 *
 *   node scripts/videos/how-to.js --out suqe-how-to-use.mp4
 *
 * It opens a new shop, adds goods with a photo and a customer, sells for
 * cash, two ways at once and on credit, takes a credit payment, prepares a
 * proforma, records a purchase and an expense, looks at the stock, counts
 * the drawer at the end of the day and adds a worker —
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
 *          --sms-log FILE (the API's log, where a demo server writes the
 *          sign-up code it would send by SMS; needed when it asks for one)
 *          --dry (no recording, short pauses: to check every step works)
 *
 * What it needs is in README.md beside it.
 */

const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const {
  ROOT, sleep, options, workDir, serve, Recorder, cut, duration, openStage, phoneNumber,
  picture, smsCode,
} = require('./lib');
const pictures = require('./pictures');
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
// Where a demo server writes the SMS it would send, for the sign-up code.
const SMS_LOG = opts['sms-log'] ? path.resolve(opts['sms-log']) : null;
// The product's photo, drawn when the film starts.
const PHOTO = path.join(WORK, 'water.png');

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
  const supplierPhone = phoneNumber('094');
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
  await phone.type('የሞባይል ቁጥር', owner);
  await phone.type('የይለፍ ቃል ይምረጡ', 'selam-1234');
  await say('ኢሜይል አያስፈልግም። «ሱቁን ይክፈቱ»ን ይንኩ።');
  await phone.tap('ሱቁን ይክፈቱ', { role: 'button', wait: 1500 });
  // Where new shops confirm their number, a code comes by SMS first.
  if (await codeAsked(phone)) {
    await say('ወደ ስልክዎ በኤስኤምኤስ የመጣውን ኮድ ያስገቡ።', 2600);
    if (!SMS_LOG) throw new Error('This server asks for an SMS code: give --sms-log the API\'s log file');
    // The sixth number typed opens the shop; there is nothing else to press.
    await phone.type('በኤስኤምኤስ የመጣው ኮድ', await smsCode(SMS_LOG, owner), { wait: 800 });
  }
  await phone.waitFor('በኋላ', { role: 'button', exact: true }, 30000);
  await sleep(DRY ? 100 : 800);
  await say('ሱቅዎ ተከፈተ! ለ3 ወር በነጻ ይጠቀሙበታል።', 3800);
  await say('የዕቃ ዓይነቶችና አላፊ ደንበኛ ተዘጋጅተውልዎታል።', 3600);
  await say('«በኋላ»ን ይንኩ። «መነሻ» ላይ ቀጥሎ የሚሠሩት ይታያል።', 2600);
  await phone.tap('በኋላ', { role: 'button', exact: true, wait: 1500 });
  await say('ለእያንዳንዱ ደረጃ ለምን እንደሚያስፈልግ ይነግርዎታል።', 4200);

  // 2. Adding goods, with a photo.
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
  await phone.reveal('ከፎቶዎችዎ');
  await say('ፎቶ ያንሱ፣ ወይም ከስልክዎ ይምረጡ።', 2400);
  await phone.chooseFile('ከፎቶዎችዎ', PHOTO, { wait: DRY ? 1500 : 2800 });
  await say('ፎቶው በኦንላይን ሱቅዎም ላይ ይታያል።', 3400);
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

  // 5. Paid two ways: part cash, part telebirr.
  await chapter(5, 'በሁለት መንገድ መክፈል', 'pay-two-ways');
  await say('ደንበኛው ከፊሉን በጥሬ፣ ከፊሉን በቴሌብር ሊከፍል ይችላል።', 2800);
  await phone.type('ዕቃ ይፈልጉ ወይም ባርኮድ ያንብቡ', 'ውሃ', { wait: 1200 });
  await phone.tap(item, { wait: 1300 });
  await phone.plus(item);
  await phone.plus(item);
  await say('«ክፍያውን ይከፋፍሉ»ን ይንኩ።', 1800);
  await phone.tap('ክፍያውን ይከፋፍሉ', { wait: 1600 });
  await say('በጥሬ የተቀበሉትን ያስገቡ። ቀሪው በቴሌብር ይሞላል።', 2600);
  await phone.type('የተቀበሉት', '20', { wait: 1800 });
  await say('«ሽያጩን ይጨርሱ»ን ይንኩ።', 1800);
  await phone.tap('ሽያጩን ይጨርሱ', { role: 'button', wait: 2200 });
  await say('ሽያጩ በሁለቱም መንገድ ተመዝግቧል።', 3400);

  // 6. Selling on credit.
  await chapter(6, 'በዱቤ መሸጥ', 'sell-on-credit');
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
  // The box itself, by what it says now: the line under it is help, not the box.
  await phone.tap('የመክፈያ ቀን የለውም', { wait: 1500 });
  await phone.tap('በ7 ቀናት ውስጥ', { wait: 1500 });
  await say('«ሽያጩን ይጨርሱ»ን ይንኩ። ዱቤው ይመዘገባል።', 2400);
  await phone.tap('ሽያጩን ይጨርሱ', { role: 'button', wait: 2600 });

  // 7. Taking a credit payment.
  await chapter(7, 'ዱቤ መቀበል', 'take-a-payment');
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

  // 8. Preparing a proforma.
  await chapter(8, 'ፕሮፎርማ ማዘጋጀት', 'proforma');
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

  // 9. Buying stock: a purchase, and the shelves fill.
  await chapter(9, 'ዕቃ ሲገዙ', 'buy-stock');
  await say('ዕቃ ሲገዙ ይመዝግቡ። ክምችቱ ራሱ ይጨምራል።', 2800);
  await phone.tab('ተጨማሪ');
  await phone.reveal('ግዢዎች');
  await phone.tap('ግዢዎች', { wait: 2000 });
  await say('«አዲስ ግዢ»ን ይንኩ።', 1800);
  await phone.tap('አዲስ ግዢ', { wait: 2200 });
  await say('የገዙትን ዕቃ ፈልገው ይንኩ።', 2200);
  await phone.type('ምን ገባ?', 'ውሃ', { wait: 1200 });
  await phone.tap(item, { wait: 1500 });
  await say('ስንት እንደገዙና የአንዱን ዋጋ ያስገቡ።', 2400);
  await phone.type('ስንት', '24');
  await phone.type('የአንዱ ዋጋ', '12');
  await say('ከማን እንደገዙ ይምረጡ። አዲስ አቅራቢ አንዴ ያስገቡ።', 2800);
  await phone.reveal('ከማን እንደመጣ');
  await phone.tap('ከማን እንደመጣ', { wait: 1500 });
  await phone.tap('አዲስ አቅራቢ…', { wait: 2200 });
  await phone.type('ስማቸው ማን ነው?', 'ሙሉጌታ ጅምላ');
  await phone.type('ስልክ ቁጥር', supplierPhone);
  await phone.tap('ይህን አቅራቢ ይጨምሩ', { role: 'button', wait: 2400 });
  await say('ሙሉውን ከከፈሉ «ወደ መደርደሪያ ይጨምሩ»ን ይንኩ።', 2600);
  // "Added …" sits over the button for four seconds; a dry run is quicker.
  if (DRY) await sleep(3000);
  await phone.reveal('ወደ መደርደሪያ ይጨምሩ', { role: 'button' });
  await phone.tap('ወደ መደርደሪያ ይጨምሩ', { role: 'button', wait: 1800 });
  await phone.tap('ይጨመር', { role: 'button', exact: true, wait: 2600 });
  await say('ግዢው በቁጥሩ ተመዝግቧል። ክምችቱም ጨምሯል።', 3800);
  await phone.backToTabs();

  // 10. Stock.
  await chapter(10, 'ክምችት', 'stock');
  await phone.tab('ክምችት');
  await say('«ክምችት» ላይ ስንት እንደቀረ ያያሉ።', 3600);
  await say('ዕቃውን ሲነኩ የገባውንና የወጣውን ያያሉ።', 2400);
  await phone.tap(item, { wait: 2500 });
  await phone.reveal('ምን እንደደረሰበት');
  await sleep(DRY ? 100 : 3200);
  await phone.backToTabs();

  // 11. Expenses: where the money goes.
  await chapter(11, 'ወጪ መመዝገብ', 'expenses');
  await say('ኪራይ፣ ደመወዝ፣ ትራንስፖርት፦ ያወጡትን ሁሉ ይመዝግቡ።', 2800);
  await phone.tab('ተጨማሪ');
  await phone.reveal('ወጪዎች');
  await phone.tap('ወጪዎች', { wait: 2000 });
  await say('«ወጪ ይመዝግቡ»ን ይንኩ።', 1800);
  await phone.tap('ወጪ ይመዝግቡ', { wait: 2200 });
  await say('ገንዘቡ ለምን እንደወጣ ይምረጡ፣ መጠኑን ያስገቡ።', 2400);
  await phone.tap('ትራንስፖርትና ጫኝ', { wait: 1000 });
  await phone.type('ምን ያህል?', '150');
  await say('«ወጪውን ያስቀምጡ»ን ይንኩ።', 1800);
  await phone.reveal('ወጪውን ያስቀምጡ', { role: 'button' });
  await phone.tap('ወጪውን ያስቀምጡ', { role: 'button', wait: 2600 });
  await say('ገንዘቡ የት እንደሄደ እዚህ ያያሉ።', 3600);
  await phone.backToTabs();

  // 12. The end of the day: what should be in the drawer, and the count.
  await chapter(12, 'የቀኑ መዝጊያ', 'end-of-day');
  await say('ማታ ሱቁን ሲዘጉ «የቀኑ መዝጊያ»ን ይክፈቱ።', 2600);
  await phone.tab('ተጨማሪ');
  await phone.reveal('የቀኑ መዝጊያ');
  await phone.tap('የቀኑ መዝጊያ', { wait: 2600 });
  await say('የዛሬ ገንዘብ በየመክፈያው መንገድ ይታያል።', 3200);
  await phone.reveal('ጠዋት በመሳቢያው የነበረ', { input: true });
  await say('ጠዋት በመሳቢያው የነበረውን መልስ ያስገቡ።', 2400);
  await phone.type('ጠዋት በመሳቢያው የነበረ', '500', { wait: 1400 });
  await say('በመሳቢያው መኖር ያለበትን ራሱ ያሰላል።', 3200);
  const expected = await phone.figureAfter('በመሳቢያው መኖር ያለበት');
  await say('ገንዘቡን ቆጥረው ያስገቡ።', 2000);
  await phone.type('አሁን የተቆጠረ', expected.replace(/,/g, ''), { wait: 900 });
  await phone.reveal('ቆጠራውን ያስቀምጡ', { role: 'button' });
  await phone.tap('ቆጠራውን ያስቀምጡ', { role: 'button', wait: 2600 });
  await say('ልክ ነው! ቢጎድል ወይም ቢበልጥ ይነግርዎታል።', 3800);
  await phone.backToTabs();

  // 13. Adding a worker.
  await chapter(13, 'ሰራተኛ መጨመር', 'add-a-worker');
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

/** After "open the shop": the SMS code screen (true), or the shop itself (false). */
async function codeAsked(phone) {
  const until = Date.now() + 30000;
  while (Date.now() < until) {
    if (await phone.find('በኤስኤምኤስ የመጣው ኮድ', { input: true })) return true;
    if (await phone.find('በኋላ', { role: 'button', exact: true })) return false;
    await sleep(250);
  }
  throw new Error('Neither the SMS code nor the new shop came up');
}

// --------------------------------------------------------------------------

async function main() {
  fs.mkdirSync(WORK, { recursive: true });
  const server = await serve({ appDir: APP_DIR, port: PORT, pages: { '/__stage.html': 'stage.html' } });
  const browser = await chromium.launch({ args: ['--no-sandbox'] });
  await picture(browser, `http://127.0.0.1:${PORT}/__stage.html`, pictures.water, PHOTO);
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
