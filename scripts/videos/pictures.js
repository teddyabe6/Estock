/**
 * Pictures the films use: a product's photo, a shop's logo.  Drawn here, in
 * the stage's own fonts, so nothing on screen is anybody else's picture.
 *
 * Each is HTML holding one element with the id "pic", which lib.picture()
 * saves as a PNG.
 */

/** A litre of water: the product the how-to video adds. */
const water = `
<div id="pic" style="width:640px;height:640px;display:flex;align-items:center;justify-content:center;
  background:radial-gradient(circle at 50% 38%,#ffffff 0%,#e0f2fe 55%,#bae6fd 100%)">
  <svg width="300" height="540" viewBox="0 0 300 540">
    <defs>
      <linearGradient id="glass" x1="0" x2="1">
        <stop offset="0" stop-color="#38bdf8" stop-opacity=".55"/>
        <stop offset=".45" stop-color="#f0f9ff" stop-opacity=".95"/>
        <stop offset="1" stop-color="#0ea5e9" stop-opacity=".6"/>
      </linearGradient>
    </defs>
    <ellipse cx="150" cy="520" rx="120" ry="14" fill="#0c4a6e" opacity=".15"/>
    <rect x="112" y="8" width="76" height="46" rx="9" fill="#1d4ed8"/>
    <rect x="112" y="40" width="76" height="8" fill="#1e3a8a" opacity=".5"/>
    <path d="M108 60 h84 v26 c44 30 60 64 60 118 v262 c0 28 -22 48 -48 48 h-108 c-26 0 -48 -20 -48 -48
      v-262 c0 -54 16 -88 60 -118 z" fill="url(#glass)" stroke="#0284c7" stroke-width="4"/>
    <path d="M70 200 c10 -40 30 -66 60 -84" stroke="#fff" stroke-width="10" fill="none" opacity=".7"
      stroke-linecap="round"/>
    <rect x="48" y="250" width="204" height="128" rx="12" fill="#1e40af"/>
    <text x="150" y="312" text-anchor="middle" font-family="Ethiopic, Latin" font-weight="700"
      font-size="52" fill="#ffffff">ውሃ</text>
    <text x="150" y="358" text-anchor="middle" font-family="Ethiopic, Latin" font-size="30"
      fill="#bfdbfe">1 ሊትር</text>
  </svg>
</div>`;

/** A 50 kg sack of sugar: the product the stock video gives a photo. */
const sugar = `
<div id="pic" style="width:640px;height:640px;display:flex;align-items:center;justify-content:center;
  background:linear-gradient(160deg,#faf6ef 0%,#eadfcd 100%)">
  <svg width="440" height="540" viewBox="0 0 440 540">
    <ellipse cx="220" cy="508" rx="190" ry="18" fill="#57442a" opacity=".18"/>
    <path d="M62 70 q158 -46 316 0 l34 410 q-192 52 -384 0 z" fill="#fdfcf9" stroke="#d8cfbf" stroke-width="5"/>
    <path d="M62 70 q-26 -34 8 -50 M378 70 q26 -34 -8 -50" stroke="#cbbfa9" stroke-width="7" fill="none"
      stroke-linecap="round"/>
    <path d="M100 120 q120 -26 240 0" stroke="#e7e0d3" stroke-width="4" fill="none"/>
    <text x="220" y="262" text-anchor="middle" font-family="Ethiopic, Latin" font-weight="700"
      font-size="96" fill="#1d4ed8">ስኳር</text>
    <rect x="122" y="300" width="196" height="76" rx="14" fill="#1d4ed8"/>
    <text x="220" y="352" text-anchor="middle" font-family="Ethiopic, Latin" font-weight="700"
      font-size="42" fill="#ffffff">50 ኪ.ግ</text>
    <path d="M90 430 q130 28 260 0" stroke="#e7e0d3" stroke-width="4" fill="none"/>
  </svg>
</div>`;

/** The promo shop's logo: its name in a ring. */
const logo = `
<div id="pic" style="width:420px;height:420px;display:flex;align-items:center;justify-content:center;
  background:#ffffff">
  <svg width="400" height="400" viewBox="0 0 400 400">
    <circle cx="200" cy="200" r="190" fill="#0f766e"/>
    <circle cx="200" cy="200" r="160" fill="none" stroke="#fbbf24" stroke-width="7"/>
    <text x="200" y="222" text-anchor="middle" font-family="Ethiopic, Latin" font-weight="700"
      font-size="104" fill="#ffffff">አበባ</text>
    <text x="200" y="286" text-anchor="middle" font-family="Ethiopic, Latin" font-size="32"
      fill="#fde68a">ጅምላና ችርቻሮ</text>
  </svg>
</div>`;

module.exports = { water, sugar, logo };
