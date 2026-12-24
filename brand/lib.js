/**
 * The parts every picture is made of: the colours, the mark, the name drawn
 * as shapes, and the two things that frame a picture — the shop's awning
 * along the top and the pocket along the bottom.
 */

const fs = require('fs');
const path = require('path');
const opentype = require('opentype.js');

const HERE = __dirname;
const ROOT = path.resolve(HERE, '..');

/** The product's own colours (mobile/lib/core/theme.dart, web globals.css). */
const C = {
  yellow: '#FBBF24',
  teal: '#0C5650',
  night: '#062926',
  green: '#0F766E',
  mist: '#E1F2EE',
  white: '#FFFFFF',
  ink: '#10201E',
};

const r = (n) => Math.round(n * 100) / 100;

// ---------------------------------------------------------------- the mark

/** An awning's stripes: straight at the top, scalloped at the foot. */
function stripes({ x0, x1, top, brow, drop, inset, n }) {
  const w = (x1 - x0) / n;
  const k = (x1 - x0 - 2 * inset) / n;
  return Array.from({ length: n }, (_, i) => {
    const a = x0 + i * w;
    const b = a + w;
    const ta = x0 + inset + i * k;
    return `M${r(ta)} ${r(top)}L${r(ta + k)} ${r(top)}L${r(b)} ${r(brow)}V${r(brow + drop)}`
      + `A${r(w / 2)} ${r(w / 2)} 0 0 1 ${r(a)} ${r(brow + drop)}V${r(brow)}Z`;
  });
}

const POCKET = 'M11 17H37V31.4C37 34 35.5 36 33.4 37L25.9 41.95C24.75 42.52 23.25 42.52 22.1 41.95L14.6 37C12.5 36 11 34 11 31.4Z';
const SEAM = 'M14.9 23.6V31.2C14.9 32.9 15.9 34.2 17.3 34.9L22.6 37.85C23.5 38.28 24.5 38.28 25.4 37.85L30.7 34.9C32.1 34.2 33.1 32.9 33.1 31.2V23.6';

/**
 * The mark on its 48 by 48 square: a shop's awning as the flap of a pocket.
 *
 * [ground] is the tile's colour, or null for the mark alone; [behind] is then
 * what it will stand on, for the thin gap under the awning.  Under about 32
 * pixels the stitching only blurs, so [small] leaves it out.
 */
function mark({
  ground = C.yellow, behind, cloth = C.teal, one = C.teal, two = C.white, stitch = C.yellow,
  small = false, round = 13, scale = 1,
} = {}) {
  const parts = stripes({ x0: 6.5, x1: 41.5, top: 7, brow: 14.6, drop: 2.4, inset: 3.4, n: 5 });
  const gap = ground || behind || C.white;
  const art = `<path d="${POCKET}" fill="${cloth}"/>`
    + `<path d="${parts.join('')}" fill="none" stroke="${gap}" stroke-width="3" stroke-linejoin="round"/>`
    + parts.map((d, i) => `<path d="${d}" fill="${i % 2 ? two : one}"/>`).join('')
    + (small ? '' : `<path d="${SEAM}" fill="none" stroke="${stitch}" stroke-width="1.5" stroke-dasharray="2.7 2.05" stroke-linecap="round"/>`);
  const placed = scale === 1 ? art : `<g transform="translate(${r(24 * (1 - scale))} ${r(24.7 * (1 - scale))}) scale(${scale})">${art}</g>`;
  return (ground ? `<rect width="48" height="48" rx="${round}" fill="${ground}"/>` : '') + placed;
}

/** One ink, for a stamp or a photocopy: the light stripes and the stitching are left out of it. */
function markOneInk(ink) {
  const parts = stripes({ x0: 6.5, x1: 41.5, top: 7, brow: 14.6, drop: 2.4, inset: 3.4, n: 5 });
  return `<mask id="cut" maskUnits="userSpaceOnUse" x="0" y="0" width="48" height="48"><rect width="48" height="48" fill="#fff"/>`
    + `<path d="${parts.join('')}" fill="#000" stroke="#000" stroke-width="3" stroke-linejoin="round"/>`
    + `<path d="${SEAM}" fill="none" stroke="#000" stroke-width="1.5" stroke-dasharray="2.7 2.05" stroke-linecap="round"/></mask>`
    + `<path d="${POCKET}" fill="${ink}" mask="url(#cut)"/>`
    // The light stripes keep a thin edge, so the awning stays one piece.
    + parts.map((d, i) => (i % 2
      ? `<path d="${d}" fill="none" stroke="${ink}" stroke-width=".8" stroke-linejoin="round"/>`
      : `<path d="${d}" fill="${ink}"/>`)).join('');
}

// --------------------------------------------------- the name, as shapes

const FONTS = {
  black: path.join(HERE, 'fonts', 'NotoSansEthiopic-Black.woff'),
  regular: path.join(ROOT, 'mobile', 'assets', 'fonts', 'NotoSansEthiopic-Regular.ttf'),
  latin: path.join(ROOT, 'mobile', 'assets', 'fonts', 'NotoSans-Bold.ttf'),
};
const loaded = {};

function font(name) {
  if (!loaded[name]) {
    const file = fs.readFileSync(FONTS[name]);
    loaded[name] = opentype.parse(file.buffer.slice(file.byteOffset, file.byteOffset + file.byteLength));
  }
  return loaded[name];
}

/** [text] as one path, its ink starting at [x], sitting on [y]. */
function word(text, { face = 'black', size, x = 0, y = 0, spacing = 0 }) {
  const f = font(face);
  const missing = [...text].filter((ch) => ch !== ' ' && f.charToGlyphIndex(ch) === 0);
  if (missing.length) throw new Error(`The ${face} font has no letter for ${missing.join(' ')}`);
  const options = { letterSpacing: spacing };
  const at = f.getPath(text, 0, 0, size, options).getBoundingBox();
  const drawn = f.getPath(text, x - at.x1, y, size, options);
  const box = drawn.getBoundingBox();
  return { d: drawn.toPathData(2), left: box.x1, right: box.x2, top: box.y1, bottom: box.y2, width: box.x2 - box.x1 };
}

/**
 * The name beside the mark.  [ink] is the first word, [quiet] the second:
 * the shop in the heaviest letters, the pocket beside it in plain ones.
 */
function lockup(brand, { ink = C.teal, quiet = ink, latin = quiet, tile = {}, withLatin = true } = {}) {
  const size = 34;
  const line = withLatin ? 28.6 : 36.2;
  const first = word(brand.name, { size, x: 57, y: line });
  const second = brand.rest ? word(brand.rest, { size, x: first.right + 8.5, y: line, face: 'regular' }) : null;
  const right = second ? second.right : first.right;
  let under = '';
  if (withLatin && brand.latin) {
    const small = word(brand.latin, { face: 'latin', size: 12.6, x: 57.4, y: 45.2, spacing: 0.03 });
    under = `<path d="${small.d}" fill="${latin}"/>`;
  }
  const width = Math.ceil(right + 1);
  return {
    width,
    height: 48,
    art: mark(tile) + `<path d="${first.d}" fill="${ink}"/>`
      + (second ? `<path d="${second.d}" fill="${quiet}"/>` : '') + under,
  };
}

/** The mark over the name, for a narrow place. */
function stacked(brand, { ink = C.teal, quiet = ink, tile = {} } = {}) {
  const first = word(brand.name, { size: 30, y: 82 });
  const second = brand.rest ? word(brand.rest, { size: 30, y: 82, x: first.right + 7, face: 'regular' }) : null;
  const wide = second ? second.right : first.right;
  const width = Math.max(64, Math.ceil(wide + 2));
  const shift = (width - wide) / 2;
  return {
    width,
    height: 90,
    art: `<g transform="translate(${r(width / 2 - 24)} 2)">${mark(tile)}</g>`
      + `<g transform="translate(${r(shift)} 0)"><path d="${first.d}" fill="${ink}"/>${second ? `<path d="${second.d}" fill="${quiet}"/>` : ''}</g>`,
  };
}

/** The name alone, [size] high, its middle at [x]: for a headline. */
function nameAt(brand, { size, x, y, ink, quiet = ink }) {
  const gap = size * 0.25;
  const first = word(brand.name, { size, y });
  const second = brand.rest ? word(brand.rest, { size, y, face: 'regular' }) : null;
  const wide = first.width + (second ? gap + second.width : 0);
  const left = x - wide / 2;
  const a = word(brand.name, { size, x: left, y });
  const b = second ? word(brand.rest, { size, x: left + first.width + gap, y, face: 'regular' }) : null;
  return `<path d="${a.d}" fill="${ink}"/>${b ? `<path d="${b.d}" fill="${quiet}"/>` : ''}`;
}

const svg = ({ width, height, art, title }) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="img"${title ? ` aria-label="${title}"` : ''}>${art}</svg>`;

// ------------------------------------------ the awning and the pocket

/**
 * The awning along the top of a picture [w] wide: [n] stripes hanging [h]
 * down, on a rail.  It casts a flat shadow, as cloth over a doorway does.
 */
function awning({ w, h, n = 9, one = C.teal, two = C.white, rail = C.night, y = 0, shade = 'rgba(6,41,38,.16)' }) {
  const wide = w / n;
  const foot = h - wide / 2;
  const parts = stripes({ x0: 0, x1: w, top: y, brow: y + foot * 0.5, drop: foot * 0.5, inset: 0, n });
  const deep = Math.round(wide * 0.15);
  return `<g><path d="${parts.join('')}" fill="${shade}" transform="translate(0 ${deep})"/>`
    + parts.map((d, i) => `<path d="${d}" fill="${i % 2 ? two : one}"/>`).join('')
    + `<rect x="0" y="${y}" width="${w}" height="${r(wide * 0.14)}" fill="${rail}"/></g>`;
}

/**
 * The pocket along the foot of a picture: its mouth hangs a little open, it
 * has a hem, and it is stitched in [stitch].  Whatever stands in the pocket
 * is drawn before it.
 */
function pocket({ w, y, h, cloth = C.teal, hem, stitch = C.yellow, sag = 26, unit = 1 }) {
  const u = unit;
  const mouth = (at) => `M0 ${r(at)}Q${w / 2} ${r(at + sag * 2 * u)} ${w} ${r(at)}`;
  const deep = 58 * u;
  const dash = `stroke="${stitch}" stroke-width="${r(5 * u)}" stroke-dasharray="${r(20 * u)} ${r(13 * u)}" stroke-linecap="round" fill="none"`;
  const side = 46 * u;
  // A little past the foot of the picture, so nothing shows under it.
  const foot = r(y + h + 20 * u);
  return `<g><path d="${mouth(y - 12 * u)}V${foot}H0Z" fill="rgba(6,41,38,.20)"/>`
    + `<path d="${mouth(y)}V${foot}H0Z" fill="${cloth}"/>`
    + `<path d="${mouth(y)}V${r(y + deep)}Q${w / 2} ${r(y + deep + sag * 2 * u)} 0 ${r(y + deep)}Z" fill="${hem}"/>`
    + `<path d="${mouth(y + deep + 15 * u)}" ${dash}/>`
    + `<path d="M${side} ${r(y + deep + 44 * u)}V${foot}M${w - side} ${r(y + deep + 44 * u)}V${foot}" ${dash}/></g>`;
}

/** The cloth of a pocket on each ground. */
const CLOTH = {
  teal: { cloth: C.teal, hem: '#0E655E', stitch: C.yellow },
  yellow: { cloth: C.yellow, hem: '#FCCB4B', stitch: C.teal },
};

module.exports = { C, CLOTH, HERE, ROOT, mark, markOneInk, word, nameAt, lockup, stacked, svg, awning, pocket, r };
