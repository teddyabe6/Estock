#!/usr/bin/env node
/**
 * Draw the whole kit: node brand/make.js [--only posts,print]
 *
 * The parts are logo, posts, video, pages, print and guide; the guide is the
 * page that shows the rest, so draw those first.
 *
 * README.md says what each file is for.  Change a word in pictures.js, or the
 * name, the offer or a contact in brand.json, and run it again.
 */

const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const { C, mark, markOneInk, lockup, stacked, svg } = require('./lib');
const { POSTS, VIDEO_COVERS, COVERS, PRINT, profile, playIcon } = require('./pictures');

const HERE = __dirname;
const brand = JSON.parse(fs.readFileSync(path.join(HERE, 'brand.json'), 'utf8'));
const at = process.argv.indexOf('--only');
const only = at > 0 ? process.argv[at + 1].split(',') : null;
const wanted = (name) => !only || only.includes(name);

const YELLOW_TILE = { ground: C.teal, cloth: C.white, one: C.yellow, stitch: C.teal };
const title = `${brand.name} ${brand.rest}`.trim();
const square = (art) => ({ width: 48, height: 48, art, title });

/** Each logo: how it is drawn, and how wide its PNG is. */
const LOGOS = {
  logo: [lockup(brand), 2000],
  'logo-for-dark': [lockup(brand, { ink: C.white }), 2000],
  'logo-for-yellow': [lockup(brand, { ink: C.teal, tile: YELLOW_TILE }), 2000],
  'logo-tall': [stacked(brand), 1200],
  'logo-tall-for-dark': [stacked(brand, { ink: C.white }), 1200],
  icon: [square(mark()), 1024],
  'icon-small': [square(mark({ small: true })), 96],
  'mark-alone': [square(mark({ ground: null, behind: C.white, two: C.yellow })), 1024],
  'one-ink-black': [square(markOneInk('#000000')), 1024],
  'one-ink-white': [square(markOneInk('#FFFFFF')), 1024],
};

async function main() {
  const browser = await chromium.launch();
  const made = [];
  const folder = (...parts) => {
    const dir = path.join(HERE, ...parts);
    fs.mkdirSync(dir, { recursive: true });
    return dir;
  };
  const open = async (html, width, height, scale = 1) => {
    const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: scale });
    await page.setContent(html);
    await page.evaluate(() => document.fonts.ready);
    return page;
  };
  const png = async (dir, name, { w, h, html }) => {
    const page = await open(html, w, h);
    await page.screenshot({ path: path.join(dir, `${name}.png`) });
    await page.close();
    made.push(path.join(dir, `${name}.png`));
  };
  const work = [];

  if (wanted('logo')) {
    const dir = folder('logo');
    for (const [name, [piece, width]] of Object.entries(LOGOS)) {
      const drawn = svg({ title, ...piece });
      const file = path.join(dir, `${brand.files}-${name}`);
      fs.writeFileSync(`${file}.svg`, `${drawn}\n`);
      const height = Math.round(width * piece.height / piece.width);
      work.push((async () => {
        const page = await open(`<body style="margin:0">${drawn.replace('<svg ', `<svg width="${width}" height="${height}" style="display:block" `)}</body>`, width, height);
        await page.screenshot({ path: `${file}.png`, omitBackground: true });
        await page.close();
        made.push(`${file}.svg`, `${file}.png`);
      })());
    }
  }
  if (wanted('posts')) for (const [name, make] of Object.entries(POSTS)) work.push(png(folder('posts'), name, make(brand)));
  if (wanted('video')) for (const [name, make] of Object.entries(VIDEO_COVERS)) work.push(png(folder('video-covers'), name, make(brand)));
  if (wanted('pages')) {
    const dir = folder('pages');
    work.push(png(dir, 'profile-picture', profile()), png(dir, 'google-play-icon', playIcon()));
    for (const [name, make] of Object.entries(COVERS)) work.push(png(dir, name, make(brand)));
  }
  if (wanted('print')) {
    const dir = folder('print');
    for (const [name, make] of Object.entries(PRINT)) {
      work.push((async () => {
        const { w, h, mm, edge, html } = make(brand);
        const page = await open(html, w, h);
        // The browser rounds a page up by a hair, which would show white at
        // its edge: the drawing is made two dots wider, and [edge] fills the
        // rest.  All of it is in the part the printer cuts off.
        const [wide, tall] = mm.map((side) => Math.round(side * 96 / 25.4));
        const scale = (wide + 2) / w;
        await page.addStyleTag({ content: `html{background:${edge}}section{height:${Math.floor(tall / scale)}px !important}` });
        await page.pdf({ path: path.join(dir, `${name}.pdf`), width: `${wide}px`, height: `${tall}px`, printBackground: true, scale });
        await page.close();
        made.push(path.join(dir, `${name}.pdf`));
      })());
    }
  }
  await Promise.all(work);
  if (wanted('guide')) made.push(...require('./guide')(brand, folder('guide')));
  await browser.close();
  const size = made.reduce((sum, file) => sum + fs.statSync(file).size, 0);
  process.stdout.write(`${made.length} files, ${(size / 1e6).toFixed(1)} MB\n`);
}

main().catch((error) => {
  process.stderr.write(`${error.stack}\n`);
  process.exit(1);
});
