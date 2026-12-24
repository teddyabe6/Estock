/**
 * Every picture in the kit, each a page of its own size.  The words are here;
 * the name, the offer and the contacts are in brand.json.
 */

const fs = require('fs');
const path = require('path');
const { C, CLOTH, HERE, ROOT, mark, lockup, nameAt, awning, pocket, r } = require('./lib');

const uri = (file, type) => `data:${type};base64,${fs.readFileSync(file).toString('base64')}`;
const face = (family, weight, file, range) => `@font-face{font-family:${family};font-weight:${weight};src:url(${uri(file, file.endsWith('.woff') ? 'font/woff' : 'font/ttf')});${range ? `unicode-range:${range};` : ''}}`;
const app = path.join(ROOT, 'mobile', 'assets', 'fonts');
const ETHIOPIC = 'U+1200-139F,U+2D80-2DDF,U+AB00-AB2F';
const FONTS = [
  face('Brand', 900, path.join(HERE, 'fonts', 'NotoSans-Black.woff')),
  face('Brand', 900, path.join(HERE, 'fonts', 'NotoSansEthiopic-Black.woff'), ETHIOPIC),
  face('Brand', 700, path.join(app, 'NotoSans-Bold.ttf')),
  face('Brand', 700, path.join(app, 'NotoSansEthiopic-Bold.ttf'), ETHIOPIC),
  face('Brand', 400, path.join(app, 'NotoSans-Regular.ttf')),
  face('Brand', 400, path.join(app, 'NotoSansEthiopic-Regular.ttf'), ETHIOPIC),
].join('');

/** One side: [art] drawn on its ground, and [words] laid over that. */
const side = ({ w, h, ground, ink, art = '', words = '' }) => `<section style="width:${w}px;height:${h}px;background:${ground};color:${ink}">
    <svg class="art" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${art}</svg>${words}</section>`;

/** A page [w] by [h] of one side, or of several to be printed one after another. */
function page(...sides) {
  const [{ w }] = sides;
  return `<!doctype html><html lang="am"><meta charset="utf-8"><style>${FONTS}
    *{box-sizing:border-box;margin:0}
    body{width:${w}px;font-family:Brand,sans-serif;font-weight:400;-webkit-print-color-adjust:exact;print-color-adjust:exact}
    section{position:relative;overflow:hidden;break-after:page;break-inside:avoid}
    section:last-child{break-after:auto}
    .art{position:absolute;left:0;top:0;display:block}
    .words{position:absolute;text-align:center}
    h1{font-weight:900;line-height:1.2;text-wrap:balance}
    p{line-height:1.45;text-wrap:balance}
    </style><body>${sides.map(side).join('')}</body></html>`;
}

/** The three grounds a picture can stand on, and what goes with each. */
const GROUND = {
  yellow: { ground: C.yellow, ink: C.night, one: C.teal, two: C.white, rail: C.night, cloth: CLOTH.teal, name: { ink: C.white }, pill: [C.yellow, C.night] },
  teal: { ground: C.teal, ink: C.white, one: C.yellow, two: C.white, rail: C.night, cloth: CLOTH.yellow, name: { ink: C.night, tile: { ground: C.teal, cloth: C.white, one: C.yellow, stitch: C.teal } }, pill: [C.night, C.yellow] },
  mist: { ground: C.mist, ink: C.night, one: C.yellow, two: C.white, rail: C.teal, cloth: CLOTH.teal, name: { ink: C.white }, pill: [C.yellow, C.night] },
};

const place = (piece, x, y, height) => `<svg x="${r(x)}" y="${r(y)}" width="${r(height * piece.width / piece.height)}" height="${height}" viewBox="0 0 ${piece.width} ${piece.height}">${piece.art}</svg>`;

/**
 * A phone [w] wide with its top at [y], showing [screen] from [from] points
 * down.  [hide] is a part of the screen to leave blank, as left, top, width
 * and height in points: a made-up phone number may be somebody's real one.
 * [shop] puts a little awning on the phone: the phone is the shop.
 */
function phone({ x, y, w, h, screen, from = 0, tilt = 0, hide = null, shop = null }) {
  const bezel = w * 0.032;
  const inside = w - bezel * 2;
  const scale = inside / 360;
  const file = path.join(HERE, 'screens', `${screen}.webp`);
  const corner = w * 0.115;
  const id = `screen-${screen}-${Math.round(x)}`;
  const shadow = r(w * 0.035);
  let art = `<rect x="${x + shadow}" y="${y + shadow}" width="${w}" height="${h}" rx="${corner}" fill="rgba(6,41,38,.20)"/>`
    + `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${corner}" fill="#0B1413"/>`
    + `<clipPath id="${id}"><rect x="${x + bezel}" y="${y + bezel}" width="${inside}" height="${h - bezel * 2}" rx="${corner - bezel}"/></clipPath>`
    + `<g clip-path="url(#${id})"><rect x="${x + bezel}" y="${y + bezel}" width="${inside}" height="${h}" fill="#F3F6F5"/>`
    + `<image x="${x + bezel}" y="${r(y + bezel + (20 - from) * scale)}" width="${inside}" href="${uri(file, 'image/webp')}"/>`
    + (hide ? `<rect x="${r(x + bezel + hide[0] * scale)}" y="${r(y + bezel + (20 - from + hide[1]) * scale)}" width="${r(hide[2] * scale)}" height="${r(hide[3] * scale)}" fill="#F3F6F5"/>` : '')
    // The strip where the clock and the battery are.
    + `<rect x="${x + bezel}" y="${y + bezel}" width="${inside}" height="${r(20 * scale)}" fill="#F3F6F5"/>`
    + `<circle cx="${x + w / 2}" cy="${r(y + bezel + 10 * scale)}" r="${r(4.2 * scale)}" fill="#0B1413"/></g>`;
  if (shop) {
    const wide = w * 1.16;
    art += `<g transform="translate(${r(x + w / 2 - wide / 2)} ${r(y - w * 0.075)})">${awning({ w: wide, h: w * 0.3, n: 7, ...shop })}</g>`;
  }
  return tilt ? `<g transform="rotate(${tilt} ${x + w / 2} ${y + h / 2})">${art}</g>` : art;
}

/** The name on the pocket, and the offer beside it. */
function label(brand, { w, y, h, side = 96, name, pill, unit = 1 }) {
  const piece = lockup(brand, { ...name, withLatin: false });
  const tall = 84 * unit;
  const top = y + h / 2 - tall / 2;
  return {
    art: place(piece, side, top, tall),
    words: brand.offer ? `<div style="position:absolute;right:${side}px;top:${r(top + 6 * unit)}px;height:${72 * unit}px;padding:0 ${34 * unit}px;border-radius:${36 * unit}px;
      background:${pill[0]};color:${pill[1]};font:900 ${36 * unit}px/${70 * unit}px Brand">${brand.offer}</div>` : '',
  };
}

/** A post: a question, one line of answer, and the screen that proves it. */
function post(brand, { on, head, text, screen, from, hide, wide = 540, size = 112 }) {
  const w = 1080;
  const h = 1350;
  const g = GROUND[on];
  const mouth = 1118;
  const top = 668;
  const name = label(brand, { y: mouth + 92, h: h - mouth - 92, name: g.name, pill: g.pill });
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: 178, one: g.one, two: g.two, rail: g.rail })
        + phone({ x: (w - wide) / 2, y: top, w: wide, h: 900, screen, from, hide })
        + pocket({ w, y: mouth, h: h - mouth, ...g.cloth }) + name.art,
      words: `<div class="words" style="left:50px;right:50px;top:206px;height:${top - 206 - 22}px;display:flex;flex-direction:column;justify-content:center;gap:20px">
        <h1 style="font-size:${size}px">${head}</h1><p style="font-size:44px;padding:0 40px">${text}</p></div>${name.words}`,
    }),
  };
}

/** The first picture anybody sees: the phone is a shop, and it is in a pocket. */
function hero(brand) {
  const w = 1080;
  const h = 1350;
  const g = GROUND.yellow;
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: nameAt(brand, { size: 208, x: w / 2, y: 262, ink: C.teal })
        + phone({ x: 255, y: 560, w: 570, h: 1000, screen: 'home', from: -46, shop: { one: C.teal, two: C.white, rail: C.night } })
        + pocket({ w, y: 1112, h: 238, ...g.cloth }),
      words: `<div class="words" style="left:60px;right:60px;top:318px"><p style="font-size:49px;font-weight:700">ዛሬ ምን ሸጡ? ምን አተረፉ?<br>ማን ዕዳ አለበት?</p></div>
        ${brand.offer ? `<div class="words" style="left:0;right:0;top:1236px"><span style="display:inline-block;padding:0 46px;border-radius:44px;background:${C.yellow};color:${C.night};font:900 42px/84px Brand">${brand.offer} ይሞክሩ</span></div>` : ''}`,
    }),
  };
}

/** What it costs to start: nothing. */
function offer(brand) {
  const w = 1080;
  const h = 1350;
  const g = GROUND.yellow;
  const name = label(brand, { y: 1210, h: 140, name: g.name, pill: g.pill });
  const tick = `<svg viewBox="0 0 48 48" style="width:62px;height:62px;flex:none"><circle cx="24" cy="24" r="24" fill="${C.teal}"/><path d="M13.5 24.5L21 32L35 17.5" fill="none" stroke="${C.yellow}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
  const line = (words) => `<li style="display:flex;align-items:center;gap:26px;font-size:50px;font-weight:700;line-height:1.3">${tick}<span>${words}</span></li>`;
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: 178, one: g.one, two: g.two, rail: g.rail }) + pocket({ w, y: 1118, h: 232, ...g.cloth }) + name.art,
      words: `<div class="words" style="left:0;right:0;top:214px;color:${C.teal};display:flex;justify-content:center;align-items:center;gap:34px">
          <span style="font:900 470px/470px Brand;letter-spacing:-.03em">3</span><span style="font:900 158px/178px Brand;text-align:left">ወር<br>በነጻ</span></div>
        <ul style="position:absolute;left:150px;right:80px;top:738px;list-style:none;padding:0;display:grid;gap:34px">
          ${line('ሁሉም ነገር ተካቷል')}${line('አሁን ምንም አይከፍሉም')}${line('እኛው እናስጀምርዎታለን')}</ul>${name.words.replace(brand.offer, 'አሁኑኑ ይጀምሩ')}`,
    }),
  };
}

/** The tray a street seller carries on the chest, hanging from its strap. */
function tray({ x, y, w }) {
  const u = w / 560;
  const at = (dx, dy, body) => `<g transform="translate(${r(x + dx * u)} ${r(y + dy * u)}) scale(${r(u)})">${body}</g>`;
  const pack = (wide, tall, fill, band, mid = 0.42) => `<rect width="${wide}" height="${tall}" rx="5" fill="${fill}"/><rect y="${r(tall * mid)}" width="${wide}" height="${r(tall * 0.2)}" fill="${band}"/><rect x="${wide - 9}" width="9" height="${tall}" rx="4" fill="rgba(6,41,38,.14)"/>`;
  const comb = `<path d="M0 6C0 2 2 0 6 0H26V150H6C2 150 0 148 0 144Z" fill="#E4572E"/>${Array.from({ length: 11 }, (_, i) => `<rect x="24" y="${10 + i * 9}" width="18" height="5" rx="2" fill="#E4572E"/>`).join('')}`;
  const buttons = `<rect width="74" height="118" rx="5" fill="#fff"/>${[[20, 24, C.green], [54, 24, '#E4572E'], [20, 58, C.yellow], [54, 58, C.green], [20, 92, '#E4572E'], [54, 92, C.yellow]].map(([cx, cy, c]) => `<circle cx="${cx}" cy="${cy}" r="12" fill="${c}"/><circle cx="${cx - 4}" cy="${cy}" r="2" fill="#fff"/><circle cx="${cx + 4}" cy="${cy}" r="2" fill="#fff"/>`).join('')}`;
  const needles = `<path d="M0 8L30 0L60 8V110H0Z" fill="${C.mist}"/><circle cx="30" cy="16" r="5" fill="${C.night}"/>${[14, 24, 34, 44].map((nx) => `<path d="M${nx} 34V92" stroke="#7C8B89" stroke-width="3" stroke-linecap="round"/>`).join('')}`;
  const thread = `<rect x="4" width="44" height="12" rx="4" fill="#C98B4B"/><rect y="12" width="52" height="62" rx="6" fill="${C.green}"/><path d="M0 24H52M0 36H52M0 48H52M0 60H52" stroke="rgba(255,255,255,.35)" stroke-width="3"/>`;
  return `<path d="M${r(x + 26 * u)} ${r(y + 60 * u)}L${r(x + 128 * u)} ${r(y - 330 * u)}M${r(x + w - 26 * u)} ${r(y + 60 * u)}L${r(x + w - 128 * u)} ${r(y - 330 * u)}" stroke="#D9A066" stroke-width="${r(20 * u)}"/>`
    + `<path d="M${r(x + 18 * u)} ${y}H${r(x + w - 18 * u)}L${r(x + w)} ${r(y + 74 * u)}H${x}Z" fill="#5E3B1B"/>`
    + at(44, -66, pack(66, 150, C.yellow, '#E4572E'))
    + at(116, -92, comb)
    + at(170, -44, buttons)
    + at(252, -84, pack(56, 170, '#fff', C.green, 0.3))
    + at(316, -48, needles)
    + at(386, -12, thread)
    + at(448, -70, pack(64, 150, C.mist, C.teal, 0.5))
    + `<path d="M${x} ${r(y + 74 * u)}H${r(x + w)}V${r(y + 196 * u)}C${r(x + w)} ${r(y + 206 * u)} ${r(x + w - 6 * u)} ${r(y + 212 * u)} ${r(x + w - 16 * u)} ${r(y + 212 * u)}H${r(x + 16 * u)}C${r(x + 6 * u)} ${r(y + 212 * u)} ${x} ${r(y + 206 * u)} ${x} ${r(y + 196 * u)}Z" fill="#A8703A"/>`
    + `<rect x="${x}" y="${r(y + 74 * u)}" width="${w}" height="${r(16 * u)}" fill="#C98B4B"/>`
    + `<path d="M${r(x + 30 * u)} ${r(y + 132 * u)}H${r(x + w - 60 * u)}M${r(x + 70 * u)} ${r(y + 170 * u)}H${r(x + w - 30 * u)}" stroke="rgba(94,59,27,.35)" stroke-width="${r(4 * u)}" stroke-linecap="round"/>`;
}

/** From the shop on the chest to the shop in the pocket. */
function story(brand) {
  const w = 1080;
  const h = 1350;
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: C.yellow,
      ink: C.night,
      art: `<rect width="${w}" height="650" fill="${C.teal}"/>`
        + tray({ x: 260, y: 206, w: 560 })
        + phone({ x: 300, y: 872, w: 480, h: 900, screen: 'home', from: -46, shop: { one: C.teal, two: C.white, rail: C.night } })
        + pocket({ w, y: 1176, h: 174, ...CLOTH.teal }),
      words: `<div class="words" style="left:0;right:0;top:466px;color:#fff"><h1 style="font-size:112px">ከሱቅ በደረቴ</h1></div>
        <div class="words" style="left:0;right:0;top:676px"><h1 style="font-size:112px;color:${C.teal}">እስከ ${brand.name} ${brand.rest}</h1></div>`,
    }),
  };
}

/** The first frame of a short video: one question, big enough for a small phone. */
function videoCover(brand, { on, head, size = 168 }) {
  const w = 1080;
  const h = 1920;
  const g = GROUND[on];
  // A profile shows only the middle of a cover, from 240 to 1680, and the
  // app's own buttons lie over the foot of it while it plays.
  const mouth = 1420;
  const name = label(brand, { y: mouth + 100, h: 150, name: g.name, pill: g.pill, side: 100, unit: 1.12 });
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: 470, n: 7, one: g.one, two: g.two, rail: g.rail })
        + pocket({ w, y: mouth, h: h - mouth, ...g.cloth }) + name.art,
      words: `<div class="words" style="left:56px;right:56px;top:500px;height:${mouth - 500}px;display:flex;align-items:center;justify-content:center"><h1 style="font-size:${size}px;line-height:1.24">${head}</h1></div>${name.words}`,
    }),
  };
}

const VIDEO_COVERS = {
  '1-profit': (b) => videoCover(b, { on: 'yellow', head: 'ዛሬ ስንት አተረፉ?', size: 190 }),
  '2-race': (b) => videoCover(b, { on: 'teal', head: 'ፕሮፎርማ፦ በእጅ ወይስ በስልክ?', size: 158 }),
  '3-story': (b) => videoCover(b, { on: 'yellow', head: `ከሱቅ በደረቴ<br>እስከ<br>${b.name} ${b.rest}`, size: 150 }),
  '4-notebook': (b) => videoCover(b, { on: 'mist', head: 'ደብተሩ ቢጠፋስ?', size: 190 }),
  '5-first-sale': (b) => videoCover(b, { on: 'teal', head: 'የመጀመሪያው ሽያጭ', size: 172 }),
};

/** The picture beside the name on Telegram, TikTok and Facebook: cut to a circle there. */
function profile() {
  return {
    w: 1080,
    h: 1080,
    html: page({ w: 1080, h: 1080, ground: C.yellow, ink: C.night, art: `<svg x="0" y="0" width="1080" height="1080" viewBox="0 0 48 48">${mark({ round: 0, scale: 0.92 })}</svg>` }),
  };
}

/** Google Play's own icon: a full square, which the shop rounds itself. */
function playIcon() {
  return {
    w: 512,
    h: 512,
    html: page({ w: 512, h: 512, ground: C.yellow, ink: C.night, art: `<svg x="0" y="0" width="512" height="512" viewBox="0 0 48 48">${mark({ round: 0 })}</svg>` }),
  };
}

/** A wide banner: Facebook's cover, and the one over an app on Google Play. */
function banner(brand, { w, h, size, sub, foot }) {
  const g = GROUND.yellow;
  const n = Math.round(w / 118);
  const mouth = h * 0.8;
  const wide = h * 0.62;
  const x = w * 0.735 - wide / 2;
  return {
    w,
    h,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: h * 0.2, n: n % 2 ? n : n + 1, one: g.one, two: g.two, rail: g.rail })
        + phone({ x, y: h * 0.33, w: wide, h: h, screen: 'home', from: -46, shop: { one: C.teal, two: C.white, rail: C.night } })
        + nameAt(brand, { size, x: w * 0.345, y: h * 0.53, ink: C.teal })
        + pocket({ w, y: mouth, h: h - mouth, ...g.cloth, unit: h / 1100, sag: 30 }),
      words: `<div class="words" style="left:${w * 0.09}px;width:${w * 0.51}px;top:${h * 0.575}px"><p style="font-size:${sub}px;font-weight:700;line-height:1.35">${foot}</p></div>`,
    }),
  };
}

// ------------------------------------------------------------------ print
//
// Ten units to the millimetre, and three millimetres more on every side than
// the size asked for: the printer cuts them off, so colour reaches the edge.

const MM = 10;
const BLEED = 3 * MM;

/** The address as a square to scan; an empty box while there is no address. */
function scan(brand, { x, y, size }) {
  const { site } = brand.contact;
  const frame = `<rect x="${x}" y="${y}" width="${size}" height="${size}" rx="${r(size * 0.07)}" fill="#fff"/>`;
  if (!site) return frame + `<rect x="${r(x + size * 0.09)}" y="${r(y + size * 0.09)}" width="${r(size * 0.82)}" height="${r(size * 0.82)}" rx="${r(size * 0.04)}" fill="none" stroke="#9AABA8" stroke-width="3" stroke-dasharray="16 11"/>`;
  const code = require('qrcode-generator')(0, 'M');
  code.addData(/^https?:/.test(site) ? site : `https://${site}`);
  code.make();
  const n = code.getModuleCount();
  const cell = (size * 0.84) / n;
  let d = '';
  for (let row = 0; row < n; row++) {
    for (let col = 0; col < n; col++) {
      if (code.isDark(row, col)) d += `M${r(x + size * 0.08 + col * cell)} ${r(y + size * 0.08 + row * cell)}h${r(cell + 0.2)}v${r(cell + 0.2)}h-${r(cell + 0.2)}z`;
    }
  }
  return `${frame}<path d="${d}" fill="${C.night}"/>`;
}

/** Name and number, or a line to write them on while they are not known. */
const line = (said, value, { size, ink, rule }) => `<div style="display:flex;align-items:flex-end;gap:${size * 0.5}px;font-size:${size}px;line-height:1.3;color:${ink}">
  <b style="flex:none">${said}</b>${value ? `<span>${value}</span>` : `<i style="flex:1;border-bottom:${Math.max(2, size * 0.05)}px solid ${rule};height:${size * 1.1}px"></i>`}</div>`;

const contacts = (brand, look) => line('ስልክ', brand.contact.phone, look) + line('ቴሌግራም', brand.contact.telegram, look)
  + (brand.contact.site ? line('ድረ ገጽ', brand.contact.site.replace(/^https?:\/\//, ''), look) : '');

const ICONS = {
  sale: '<path d="M13 8H35V41L30.6 37.6L26.2 41L21.8 37.6L17.4 41L13 37.6Z"/><path d="M19 17H29M19 24H29"/>',
  credit: '<path d="M12 8H33A3 3 0 0 1 36 11V40H15A3 3 0 0 1 12 37Z"/><path d="M12 35H36M19 8V35"/><path d="M25 18H30M25 25H30"/>',
  stock: '<path d="M8 17L24 9L40 17V34L24 41L8 34Z"/><path d="M8 17L24 25L40 17M24 25V41M16 13L32 21"/>',
  proforma: '<path d="M41 8L8 21.5L19.5 26L33 15L23 28.5V39L29 32L36 36Z"/>',
  profit: '<path d="M8 39H40"/><path d="M13 39V28M21 39V21M29 39V25M37 39V12"/><path d="M11 18L20 11L28 15L37 6"/>',
  online: '<circle cx="24" cy="24" r="16"/><path d="M8 24H40M24 8C29 13 30.5 18 30.5 24S29 35 24 40C19 35 17.5 30 17.5 24S19 13 24 8Z"/>',
};

const icon = (name, size) => `<svg viewBox="0 0 48 48" width="${size}" height="${size}" style="flex:none"><rect width="48" height="48" rx="14" fill="${C.teal}"/><g transform="translate(6 6) scale(.75)" fill="none" stroke="${C.yellow}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round">${ICONS[name]}</g></svg>`;

/** The flyer, A5, both sides. */
function flyer(brand) {
  const w = 148 * MM + 2 * BLEED;
  const h = 210 * MM + 2 * BLEED;
  const g = GROUND.yellow;
  const front = {
    w,
    h,
    ground: g.ground,
    ink: g.ink,
    art: nameAt(brand, { size: 286, x: w / 2, y: 400, ink: C.teal })
      + phone({ x: w / 2 - 420, y: 880, w: 840, h: 1500, screen: 'home', from: -46, shop: { one: C.teal, two: C.white, rail: C.night } })
      + pocket({ w, y: 1800, h: h - 1800, ...g.cloth, unit: 1.45 }),
    words: `<div class="words" style="left:120px;right:120px;top:478px"><p style="font-size:72px;font-weight:700">ዛሬ ምን ሸጡ? ምን አተረፉ?<br>ማን ዕዳ አለበት?</p></div>
      ${brand.offer ? `<div class="words" style="left:0;right:0;top:1978px"><span style="display:inline-block;padding:0 66px;border-radius:60px;background:${C.yellow};color:${C.night};font:900 60px/118px Brand">${brand.offer} ይሞክሩ</span></div>` : ''}`,
  };
  const does = [
    ['sale', 'ሽያጭ', 'ኢንተርኔት ባይኖርም ይሽጡ'],
    ['credit', 'ዱቤ', 'ማን፣ ስንት፣ መቼ እንደሚከፍል'],
    ['stock', 'ክምችት', 'ሊያልቅ ሲል አስቀድሞ ይነግርዎታል'],
    ['proforma', 'ፕሮፎርማ', 'ሎጎዎን ይዞ በቴሌግራም ይላካል'],
    ['profit', 'ትርፍና ወጪ', 'ገንዘቡ የት እንደሄደ ይወቁ'],
    ['online', 'ኦንላይን ሱቅ', 'ዕቃዎን ለሁሉም ያሳዩ'],
  ];
  const steps = ['መተግበሪያውን ያውርዱ', 'ሱቅዎን ይክፈቱ', 'የመጀመሪያውን ሽያጭ ይሽጡ'];
  const back = {
    w,
    h,
    ground: C.white,
    ink: C.night,
    art: awning({ w, h: 250, one: C.yellow, two: C.mist, rail: C.teal })
      + pocket({ w, y: 1560, h: h - 1560, ...CLOTH.teal, unit: 1.45 })
      + scan(brand, { x: w - 140 - 330, y: 1770, size: 310 }),
    words: `<div class="words" style="left:80px;right:80px;top:308px"><h1 style="font-size:104px;color:${C.teal}">${brand.name} ምን ያደርግልዎታል?</h1></div>
      <div style="position:absolute;left:130px;right:110px;top:512px;display:grid;grid-template-columns:1fr 1fr;gap:54px 50px">
        ${does.map(([name, head, text]) => `<div style="display:flex;gap:28px;align-items:center">${icon(name, 128)}<div style="min-width:0"><div style="font:900 54px/1.25 Brand">${head}</div><div style="font-size:38px;line-height:1.35">${text}</div></div></div>`).join('')}</div>
      <div style="position:absolute;left:130px;right:110px;top:1140px"><div style="font:900 66px/1.2 Brand;color:${C.teal}">እንዴት ይጀምራሉ?</div>
        <div style="display:grid;gap:18px;margin-top:26px">${steps.map((step, i) => `<div style="display:flex;align-items:center;gap:30px;font:700 50px/1.3 Brand"><span style="flex:none;width:74px;height:74px;border-radius:50%;background:${C.yellow};color:${C.night};font:900 44px/72px Brand;text-align:center">${i + 1}</span>${step}</div>`).join('')}</div></div>
      <div style="position:absolute;left:140px;width:800px;top:1772px;display:grid;gap:${brand.contact.site ? 14 : 30}px">${contacts(brand, { size: brand.contact.site ? 50 : 54, ink: C.white, rule: 'rgba(255,255,255,.55)' })}</div>
      <p style="position:absolute;left:140px;right:140px;bottom:62px;font-size:29px;color:#CFE6E1">የ${brand.name} ደረሰኝ የሽያጭ መዝገብ ነው፤ የታክስ ደረሰኝ አይደለም።</p>`,
  };
  return { w, h, mm: [154, 216], edge: C.teal, html: page(front, back) };
}

/** For the first shops' windows: a round badge, ten centimetres across. */
function founderSticker(brand) {
  const w = 100 * MM + 2 * BLEED;
  const c = w / 2;
  const arc = (radius, over) => (over
    ? `M${c - radius} ${c}A${radius} ${radius} 0 0 1 ${c + radius} ${c}`
    : `M${c - radius} ${c}A${radius} ${radius} 0 0 0 ${c + radius} ${c}`);
  return {
    w,
    h: w,
    mm: [106, 106],
    edge: C.yellow,
    html: page({
      w,
      h: w,
      ground: C.yellow,
      ink: C.night,
      art: `<circle cx="${c}" cy="${c}" r="462" fill="${C.teal}"/>`
        + `<circle cx="${c}" cy="${c}" r="438" fill="none" stroke="${C.yellow}" stroke-width="7" stroke-dasharray="26 17" stroke-linecap="round"/>`
        + `<path id="over" d="${arc(312, true)}" fill="none"/><path id="under" d="${arc(384, false)}" fill="none"/>`
        + `<text font-family="Brand" font-weight="900" font-size="112" fill="#fff" text-anchor="middle"><textPath href="#over" startOffset="50%">መሥራች ሱቅ</textPath></text>`
        + `<text font-family="Brand" font-weight="700" font-size="66" fill="${C.yellow}" text-anchor="middle"><textPath href="#under" startOffset="50%">${brand.name} ${brand.rest} · 2019 ዓ.ም.</textPath></text>`
        + `<svg x="${c - 235}" y="${c - 225}" width="470" height="470" viewBox="0 0 48 48">${mark({ ground: null, behind: C.teal, cloth: C.white, one: C.yellow, two: C.white, stitch: C.teal })}</svg>`,
    }),
  };
}

/** For any shop's window: what its customers gain, and a strip to write its number on. */
function windowSticker(brand) {
  const w = 150 * MM + 2 * BLEED;
  const g = GROUND.yellow;
  const name = label({ ...brand, offer: '' }, { y: 1330, h: 200, side: 110, name: g.name, pill: g.pill, unit: 1.5 });
  return {
    w,
    h: w,
    mm: [156, 156],
    edge: C.teal,
    html: page({
      w,
      h: w,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: 290, one: g.one, two: g.two, rail: g.rail })
        + `<rect x="150" y="960" width="${w - 300}" height="180" rx="34" fill="#fff"/>`
        + pocket({ w, y: 1226, h: w - 1226, ...g.cloth, unit: 1.3 }) + name.art,
      words: `<div class="words" style="left:90px;right:90px;top:330px;height:600px;display:flex;align-items:center;justify-content:center"><h1 style="font-size:156px;line-height:1.24">ፕሮፎርማ በቴሌግራም እንልካለን</h1></div>
        <div style="position:absolute;left:200px;top:1012px;font:900 60px/76px Brand;color:${C.teal}">ስልክ</div>`,
    }),
  };
}

/** What you leave behind after a visit, both sides. */
function card(brand) {
  const w = 90 * MM + 2 * BLEED;
  const h = 50 * MM + 2 * BLEED;
  const g = GROUND.yellow;
  const piece = lockup(brand, { ink: C.teal, tile: { ground: C.teal, cloth: C.white, one: C.yellow, stitch: C.teal } });
  const tall = 176;
  return {
    w,
    h,
    mm: [96, 56],
    edge: C.yellow,
    html: page({
      w,
      h,
      ground: g.ground,
      ink: g.ink,
      art: awning({ w, h: 150, one: g.one, two: g.two, rail: g.rail }) + place(piece, (w - tall * piece.width / 48) / 2, 232, tall),
      words: `<p class="words" style="left:0;right:0;top:446px;font-size:31px;font-weight:700">ዛሬ ምን ሸጡ? ምን አተረፉ? ማን ዕዳ አለበት?</p>`,
    }, {
      w,
      h,
      ground: C.white,
      ink: C.night,
      art: `<rect width="${w}" height="${BLEED + 26}" fill="${C.teal}"/>` + (brand.contact.site ? scan(brand, { x: w - 270, y: 330, size: 190 }) : `<svg x="${w - 230}" y="360" width="150" height="150" viewBox="0 0 48 48">${mark()}</svg>`),
      words: `<div style="position:absolute;left:84px;width:${w - 84 - 300}px;top:128px;display:grid;gap:26px">${line('ስም', '', { size: 38, ink: C.night, rule: '#9AABA8' })}${contacts(brand, { size: 38, ink: C.night, rule: '#9AABA8' })}</div>
        ${brand.offer ? `<div style="position:absolute;left:84px;bottom:74px;padding:0 30px;border-radius:32px;background:${C.yellow};font:900 34px/62px Brand">${brand.offer} ይሞክሩ</div>` : ''}`,
    }),
  };
}

const PRINT = {
  'flyer-a5': flyer,
  'sticker-founding-shop-10cm': founderSticker,
  'sticker-window-15cm': windowSticker,
  'card-9x5cm': card,
};

const COVERS = {
  'facebook-cover': (b) => banner(b, { w: 1640, h: 720, size: 150, sub: 38, foot: 'ዛሬ ምን ሸጡ? ምን አተረፉ? ማን ዕዳ አለበት?' }),
  'google-play-banner': (b) => banner(b, { w: 1024, h: 500, size: 92, sub: 26, foot: 'ሽያጭ፣ ዱቤ፣ ዕቃ፣ ትርፍ በአማርኛ' }),
};

const POSTS = {
  '1-suqe-bekise': hero,
  '2-dube': (b) => post(b, { on: 'teal', head: 'ዱቤ ረስተው ያውቃሉ?', text: `ማን፣ ስንት፣ መቼ እንደሚከፍል ${b.name} ያስታውስዎታል።`, screen: 'credit-list', wide: 500 }),
  '3-proforma': (b) => post(b, { on: 'mist', head: 'ደንበኛ ዋጋ ጠየቀዎት?', text: 'የሱቅዎ ሎጎ ያለበት ፕሮፎርማ በቴሌግራም ይላኩ።', screen: 'proforma-sent', hide: [50, 116, 180, 19], wide: 500 }),
  '4-cash': (b) => post(b, { on: 'teal', head: 'ማታ ገንዘቡ አይገጥምም?', text: `በመሳቢያው ስንት መኖር እንዳለበት ${b.name} ይነግርዎታል።`, screen: 'day-short', size: 104 }),
  '5-stock': (b) => post(b, { on: 'yellow', head: 'ዕቃዎ ሳያውቁት ያልቃል?', text: `ሊያልቅ ሲል ${b.name} አስቀድሞ ይነግርዎታል።`, screen: 'stock-list', from: 252, wide: 500, size: 106 }),
  '6-offline': (b) => post(b, { on: 'mist', head: 'ኢንተርኔት ጠፋ?', text: 'ሽያጩ አይቆምም። ኢንተርኔት ሲመለስ ራሱ ይልካል።', screen: 'offline-line', size: 124 }),
  '7-staff': (b) => post(b, { on: 'teal', head: 'ማን ምን እንደሸጠ አያውቁም?', text: 'እያንዳንዱ ሽያጭ ማን እንደሸጠው ጭምር ይታያል።', screen: 'sales-list', wide: 500, size: 104 }),
  '8-free': offer,
  '9-story': story,
};

module.exports = { POSTS, VIDEO_COVERS, COVERS, PRINT, profile, playIcon, phone, tray };
