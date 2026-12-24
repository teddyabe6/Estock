/**
 * The brand guide: one page that shows the name, the mark, the colours and
 * every picture, and says how to use them.  It is written to guide/, with
 * smaller copies of the pictures beside it.
 */

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { C, HERE, mark, markOneInk, lockup, nameAt, svg, awning, word } = require('./lib');
const { phone, tray } = require('./pictures');

/** How well two colours read together (WCAG): 4.5 for text, 3 for big letters. */
function contrast(a, b) {
  const light = (hex) => {
    const [r, g, bl] = [1, 3, 5].map((i) => {
      const c = parseInt(hex.slice(i, i + 2), 16) / 255;
      return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  };
  const [hi, lo] = [light(a), light(b)].sort((x, y) => y - x);
  return ((hi + 0.05) / (lo + 0.05)).toFixed(1);
}

const ON_YELLOW = { ground: C.teal, cloth: C.white, one: C.yellow, stitch: C.teal };
const picture = (piece, title, extra = '') => svg({ title, ...piece }).replace('<svg ', `<svg ${extra} `);
const box = (art, title, extra = '') => picture({ width: 48, height: 48, art }, title, extra);

module.exports = function guide(brand, out) {
  const full = `${brand.name} ${brand.rest}`.trim();
  const images = path.join(out, 'img');
  fs.mkdirSync(images, { recursive: true });
  const small = (from, name, width) => {
    const file = path.join(images, `${name}.webp`);
    execFileSync('ffmpeg', ['-y', '-hide_banner', '-loglevel', 'error', '-i', from, '-vf', `scale=${width}:-2:flags=lanczos`,
      '-c:v', 'libwebp', '-quality', '84', '-compression_level', '6', file]);
    return `img/${name}.webp`;
  };
  const all = (dir, width) => fs.readdirSync(path.join(HERE, dir)).filter((f) => f.endsWith('.png')).sort()
    .map((f) => [f.replace(/\.png$/, ''), small(path.join(HERE, dir, f), `${dir}-${f.replace(/\.png$/, '')}`, width)]);
  const posts = all('posts', 720);
  const videos = all('video-covers', 480);
  const pages = Object.fromEntries(all('pages', 1100));
  const prints = {};
  for (const [name, count] of [['flyer-a5', 2], ['sticker-founding-shop-10cm', 1], ['sticker-window-15cm', 1], ['card-9x5cm', 2]]) {
    execFileSync('pdftoppm', ['-r', '110', '-png', path.join(HERE, 'print', `${name}.pdf`), path.join(images, name)]);
    for (let i = 1; i <= count; i++) {
      const png = path.join(images, `${name}-${i}.png`);
      prints[`${name}-${i}`] = small(png, `print-${name}-${i}`, name.startsWith('card') ? 418 : 660);
      fs.unlinkSync(png);
    }
  }

  const alt = {
    '1-suqe-bekise': 'The name over a phone with a shop awning, standing in a pocket',
    '2-dube': 'Have you ever forgotten a debt? Over the credit screen',
    '3-proforma': 'A customer asked for a price? Over a proforma just sent',
    '4-cash': 'The evening cash does not match? Over the cash count screen',
    '5-stock': 'Goods run out before you know? Over the stock screen',
    '6-offline': 'Internet gone? Over a sale being made offline',
    '7-staff': 'Who sold what? Over the list of sales',
    '8-free': 'Three months free',
    '9-story': 'From a street seller’s tray to a phone in a pocket',
  };
  const say = {
    '1-suqe-bekise': 'Who we are', '2-dube': 'Credit', '3-proforma': 'Proforma', '4-cash': 'Evening cash', '5-stock': 'Stock',
    '6-offline': 'No internet', '7-staff': 'Staff', '8-free': 'The offer', '9-story': 'The story',
  };

  // -------------------------------------------------------- the drawings
  const stripeW = 84;
  const strip = (one, two, rail) => {
    const art = awning({ w: stripeW * 2, h: 96, n: 2, one, two, rail });
    return `url("data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="${stripeW * 2}" height="112" viewBox="0 0 ${stripeW * 2} 112">${art}</svg>`)}")`;
  };
  const scene = `<svg viewBox="0 0 700 640" role="img" aria-label="A phone wearing a shop awning, standing in a pocket">${
    phone({ x: 110, y: 56, w: 480, h: 900, screen: 'home', from: -46, shop: { one: C.teal, two: C.white, rail: C.night } })}</svg>`;
  const mouth = (cloth, hem, stitch) => `<svg class="mouth" viewBox="0 0 1200 150" preserveAspectRatio="none" aria-hidden="true">
    <path d="M0 6Q600 74 1200 6V150H0Z" fill="rgba(6,41,38,.2)"/><path d="M0 16Q600 84 1200 16V151H0Z" fill="${cloth}"/>
    <path d="M0 16Q600 84 1200 16V62Q600 130 0 62Z" fill="${hem}"/><path d="M0 74Q600 142 1200 74" fill="none" stroke="${stitch}" stroke-width="3.5" stroke-dasharray="13 9" stroke-linecap="round" vector-effect="non-scaling-stroke"/></svg>`;
  const flap = `<svg viewBox="6 5 36 17" role="img" aria-label="A shop awning">${mark({ ground: null, behind: 'transparent' }).replace(/<path d="M11 17[^>]*>/, '').replace(/<path d="M14\.9[^>]*>/, '').replace(/<path d="[^"]*" fill="none" stroke="transparent"[^>]*>/, '').replaceAll(`fill="${C.white}"`, `fill="${C.yellow}"`)}</svg>`;
  const cloth = `<svg viewBox="6 13 36 33" role="img" aria-label="A stitched pocket"><path d="M11 17H37V31.4C37 34 35.5 36 33.4 37L25.9 41.95C24.75 42.52 23.25 42.52 22.1 41.95L14.6 37C12.5 36 11 34 11 31.4Z" fill="${C.teal}"/><path d="M14.9 21.4V31.2C14.9 32.9 15.9 34.2 17.3 34.9L22.6 37.85C23.5 38.28 24.5 38.28 25.4 37.85L30.7 34.9C32.1 34.2 33.1 32.9 33.1 31.2V21.4" fill="none" stroke="${C.yellow}" stroke-width="1.5" stroke-dasharray="2.7 2.05" stroke-linecap="round"/></svg>`;
  const wordmark = (() => {
    const first = word(brand.name, { size: 100, y: 80 });
    const second = brand.rest ? word(brand.rest, { size: 100, y: 80, face: 'regular' }) : { width: -25 };
    const width = Math.ceil(first.width + 25 + second.width + 4);
    return `<svg viewBox="0 0 ${width} 92" aria-hidden="true">${nameAt(brand, { size: 100, x: width / 2, y: 80, ink: C.teal })}</svg>`;
  })();
  const story = `<svg viewBox="0 0 640 520" role="img" aria-label="A street seller’s wooden tray of needles, buttons and combs, hanging from its strap">${tray({ x: 60, y: 250, w: 520 })}</svg>`;
  const names = [
    [{ name: 'ሱቄ', rest: '', latin: 'Suqe' }, 'now', 'The name today', 'A shopping app for Ethiopia already has this exact name, and a shop manager is called “Suke”.'],
    [{ name: 'ሱቄ', rest: 'በኪሴ', latin: 'Suqe Bekise' }, 'pick', 'My advice', 'Keeps ሱቄ, rhymes, and says what the app does. No app with this name turned up in the search.'],
    [{ name: 'ቆጠራ', rest: '', latin: 'Kotera' }, 'spare', 'The spare', '“The count.” For the day the trademark office says ሱቄ belongs to somebody else.'],
  ];
  const fields = [
    ['Awning yellow', C.yellow, C.night, 'The first thing people see. Grounds, stripes, stitching.', 34],
    ['Pocket green', C.teal, C.white, 'The pocket, big words on yellow, every second picture.', 26],
    ['White', C.white, C.night, 'Stripes, and room to breathe.', 14],
    ['Mist', C.mist, C.night, 'A quiet ground, for variety.', 12],
    ['Night', C.night, C.white, 'Words on yellow. The awning’s rail.', 14],
  ];
  const pairs = [
    [C.yellow, C.night, 'ማንኛውም ጽሑፍ', 'Any words'],
    [C.teal, C.white, 'ማንኛውም ጽሑፍ', 'Any words'],
    [C.night, C.yellow, 'ማንኛውም ጽሑፍ', 'Any words'],
    [C.yellow, C.teal, 'ትልቅ ጽሑፍ', 'Big words'],
    [C.white, C.yellow, 'አይታይም', 'Never: too pale to read'],
  ];
  const wrong = [
    [`<div class="bad" style="transform:scaleX(1.45)">${box(mark(), 'The icon, stretched')}</div>`, 'Do not stretch it'],
    [`<div class="bad">${box(mark({ ground: '#7C3AED', cloth: '#F472B6', one: '#F472B6', two: '#FDE68A', stitch: '#7C3AED' }), 'The icon in other colours')}</div>`, 'Do not change its colours'],
    [`<div class="bad" style="transform:rotate(-17deg)">${box(mark(), 'The icon, tilted')}</div>`, 'Do not tilt it'],
    [`<div class="bad busy">${picture(lockup(brand, { withLatin: false }), 'The logo on a busy picture')}</div>`, 'Do not put it on a busy photo'],
  ];
  const files = [
    ['Telegram, TikTok and Facebook profile', 'pages/profile-picture.png'],
    ['Facebook page cover', 'pages/facebook-cover.png'],
    ['Posts on Telegram and Facebook', 'posts/1 … 9'],
    ['First frame of a TikTok video', 'video-covers/1 … 5'],
    ['Google Play', 'pages/google-play-icon.png, google-play-banner.png'],
    ['On a white page', `logo/${brand.files}-logo.png`],
    ['On a dark ground', `logo/${brand.files}-logo-for-dark.png`],
    ['On yellow', `logo/${brand.files}-logo-for-yellow.png`],
    ['Smaller than a fingernail', `logo/${brand.files}-icon-small.png`],
    ['A stamp, or a one-colour print', `logo/${brand.files}-one-ink-black.png`],
    ['For a printer or a sign maker', 'print/*.pdf, and the .svg beside each logo'],
  ];

  const html = `<title>Suqe brand guide</title>
<meta name="claude:search" content="The brand guide for the shop app ሱቄ (Suqe): name, logo, colours, letters, voice, and every ready picture for Telegram, TikTok, Facebook and print. A visual style guide in yellow and deep green, built around a striped shop awning and a stitched pocket.">
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Noto+Sans+Ethiopic:wght@400;700;900&family=Noto+Sans:wght@400;600;700;900&display=swap">
<style>
:root{color-scheme:light dark;--bg:light-dark(#fff,#0a1f1d);--ink:light-dark(${C.night},#eaf4f1);--soft:light-dark(#3f5653,#a9c2bd);--panel:light-dark(${C.mist},#103532);--rule:light-dark(#cfe0dc,#24504b);--strong:light-dark(${C.teal},${C.yellow})}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}
html{scroll-padding-top:24px}
body{background:var(--bg);color:var(--ink);font:17px/1.55 "Noto Sans","Noto Sans Ethiopic",system-ui,sans-serif;overflow-x:clip;margin:0}
svg{display:block;width:100%;height:auto}img{display:block;width:100%;height:auto}
.band{padding-block:clamp(44px,6vw,84px);padding-left:max(5vw,16px,env(safe-area-inset-left,0px));padding-right:max(5vw,16px,env(safe-area-inset-right,0px))}
.in{max-width:1160px;margin-inline:auto}
h1,h2,h3,p,ul,ol,figure{margin:0}
h2{font-weight:900;font-size:clamp(30px,4.4vw,46px);line-height:1.1;text-wrap:balance;letter-spacing:-.01em}
h3{font-weight:700;font-size:20px;line-height:1.3}
.lead{max-width:62ch;margin-top:14px;color:var(--soft);font-size:18px}
.am{font-family:"Noto Sans Ethiopic","Noto Sans",sans-serif}
.awn{height:112px;background-repeat:repeat-x;background-position:50% 0;background-size:168px 112px}
.hero{background:${C.yellow};color:${C.night};position:relative;overflow:hidden}
.hero .in{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:24px;align-items:center;padding-top:20px}
.hero .words{padding-bottom:120px}
.hero h1{max-width:560px}
.hero h1 span{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}
.hero p{font-size:clamp(19px,2.2vw,25px);line-height:1.45;font-weight:600;margin-top:26px;max-width:26em}
.hero .links{display:flex;flex-wrap:wrap;gap:10px 22px;margin-top:26px;font-size:16px}
.hero a{color:${C.night};font-weight:700;text-underline-offset:4px;padding-block:8px}
.scene{align-self:end;max-width:560px;justify-self:center;width:100%;margin-bottom:-4px}
:root{--mouth:clamp(84px,11vw,140px)}.mouth{position:absolute;left:0;right:0;bottom:-1px;height:var(--mouth);width:100%}
.names{display:grid;grid-template-columns:1fr 1.35fr 1fr;gap:20px;margin-top:34px;align-items:stretch}
.names>div{border-radius:22px;padding:26px;display:flex;flex-direction:column;gap:18px;background:var(--panel)}
.names .logo{background:#fff;border-radius:14px;padding:26px 20px;display:grid;place-items:center;min-height:128px}
.names .logo svg{max-width:220px}
.names .pick{background:${C.yellow};color:${C.night}}.names .pick .logo{background:none;padding-inline:0}.names .pick .logo svg{max-width:360px}
.names p{font-size:16px}
.story{background:${C.teal};color:#fff}
.story .in{display:grid;grid-template-columns:minmax(0,.9fr) minmax(0,1.1fr);gap:clamp(20px,5vw,72px);align-items:center}
.story .art{margin-top:calc(-1*clamp(44px,6vw,84px));max-width:480px}
.story h2{color:${C.yellow}}.story p{margin-top:18px;font-size:19px;max-width:34em}
.sum{display:flex;align-items:center;gap:clamp(12px,3vw,40px);margin-top:34px;font-weight:900;font-size:clamp(28px,5vw,56px);color:var(--strong)}
.sum>div{flex:1 1 0;max-width:230px;background:#fff;border-radius:22px;padding:clamp(12px,2.4vw,28px)}.sum>div:last-child{background:none;padding:0}
.sum>.flap svg{margin-block:26%}
.on{display:grid;grid-template-columns:repeat(4,1fr);gap:16px;margin-top:40px}
.on figure>div{border-radius:18px;padding:22px 18px;height:140px;display:grid;place-items:center}
.on svg{max-width:210px;max-height:84px}figcaption{font-size:15px;color:var(--soft);margin-top:10px}
.rules{display:grid;grid-template-columns:1fr 1fr;gap:clamp(22px,4vw,56px);margin-top:44px;align-items:start}
.space{background:#fff;border-radius:18px;padding:18px}
.wrong{display:grid;grid-template-columns:repeat(2,1fr);gap:16px}
.wrong figure>div:first-child{background:#fff;border-radius:18px;height:128px;display:grid;place-items:center;overflow:hidden}
.bad{width:66px}.bad.busy{width:100%;height:100%;display:grid;place-items:center;padding:0 16px;background:repeating-linear-gradient(35deg,#b45309 0 9px,#fde68a 9px 15px,#0f766e 15px 27px,#e4572e 27px 33px)}
.fields{display:flex;margin-top:34px}
.fields div{padding:22px 18px 20px;min-height:270px;display:flex;flex-direction:column;justify-content:flex-end;gap:3px}
.fields b{font-size:19px;line-height:1.2}.fields code{font:600 16px/1.4 "Noto Sans",sans-serif}.fields span{font-size:14.5px;line-height:1.4;margin-top:6px}
.pairs{display:grid;grid-template-columns:repeat(5,1fr);gap:14px;margin-top:22px}
.pairs p:first-child{border-radius:14px;padding:20px 10px;text-align:center;font-weight:900;font-size:22px;line-height:1.3}
.type{background:var(--panel)}
.type .in{display:grid;grid-template-columns:1.2fr 1fr;gap:clamp(24px,5vw,72px);align-items:end}
.big{font-weight:900;font-size:clamp(46px,8.4vw,104px);line-height:1.16;color:var(--strong)}
.plain{font-size:24px;line-height:1.6}
.how{display:grid;grid-template-columns:minmax(0,430px) minmax(0,1fr);gap:clamp(24px,5vw,72px);align-items:center;margin-top:34px}
.how ol{list-style:none;padding:0;display:grid;gap:22px}.how li{display:grid;grid-template-columns:44px 1fr;gap:16px;align-items:start}
.how li i{font:900 20px/44px "Noto Sans",sans-serif;width:44px;height:44px;border-radius:50%;background:${C.yellow};color:${C.night};text-align:center}
.pin{position:relative}.pin i{position:absolute;font:900 18px/38px "Noto Sans",sans-serif;width:38px;height:38px;border-radius:50%;background:#fff;color:${C.teal};text-align:center;box-shadow:0 2px 0 rgba(6,41,38,.35)}
.pin img,.posts img,.reel img,.print img{border-radius:12px}
.posts{display:grid;grid-template-columns:repeat(3,1fr);gap:22px 18px;margin-top:34px}
.reel{display:flex;gap:16px;overflow-x:auto;scroll-snap-type:x mandatory;margin-top:26px;padding-bottom:10px}
.reel figure{flex:0 0 clamp(150px,18%,220px);scroll-snap-align:start}
.wide{display:grid;grid-template-columns:2.1fr 1fr;gap:18px;margin-top:40px;align-items:start}.wide img{border-radius:12px}
.wide .round{border-radius:50%;max-width:190px;margin-inline:auto}
.print{display:grid;grid-template-columns:repeat(12,1fr);gap:24px 20px;margin-top:34px;align-items:end}
.print img{box-shadow:0 1px 3px rgba(6,41,38,.35)}
.print figure:nth-child(-n+2){grid-column:span 3}.print figure:nth-child(3){grid-column:span 3}.print figure:nth-child(4){grid-column:span 3}.print figure:nth-child(n+5){grid-column:span 4}
.note{grid-column:span 4;align-self:center;background:${C.yellow};color:${C.night};border-radius:16px;padding:20px 22px;font-size:18px;line-height:1.5}
.talk{display:grid;grid-template-columns:1fr 1fr;gap:clamp(20px,4vw,56px);margin-top:30px}
.talk ul{list-style:none;padding:0;margin-top:12px}.talk li{padding:13px 0;border-top:1px solid var(--rule);font-size:20px;line-height:1.45}
.talk .no li{color:var(--soft);text-decoration:line-through;text-decoration-thickness:1px}
table{border-collapse:collapse;width:100%;margin-top:26px}td{padding:13px 14px 13px 0;border-top:1px solid var(--rule);vertical-align:top}td+td{font-weight:600;overflow-wrap:anywhere}
.foot{background:${C.teal};color:#fff;position:relative;padding-top:150px;margin-top:40px}
.foot .mouth{top:calc(var(--mouth)*-.36);bottom:auto}.foot .logo{max-width:300px}.foot p{margin-top:20px;max-width:56ch}
@media(max-width:860px){.hero .in{grid-template-columns:1fr}.hero .words{padding-bottom:0}.scene{max-width:400px}.names,.rules,.talk,.type .in,.story .in,.how,.wide{grid-template-columns:1fr}.names .pick{order:-1}.story .art{max-width:330px;margin-inline:auto}.on{grid-template-columns:1fr 1fr}.pairs{grid-template-columns:repeat(auto-fit,minmax(150px,1fr))}.how .pin{max-width:400px}.print figure:nth-child(n){grid-column:span 6}.note{grid-column:1/-1}}
@media(max-width:620px){body{font-size:16px}.fields{flex-direction:column}.fields div{flex:none!important;min-height:0;padding:20px 18px}.fields div:nth-child(1){padding-top:72px}.fields div:nth-child(2){padding-top:48px}.posts{gap:16px 10px}.posts figcaption{font-size:14px}.reel figure{flex-basis:44%}.on figure>div{height:112px}}
</style>
<header class="hero">
  <div class="awn" style='background-image:${strip(C.teal, C.white, C.night)}'></div>
  <div class="band" style="padding-block:0"><div class="in">
    <div class="words"><h1>${wordmark}<span>${full}: the Suqe brand guide</span></h1>
      <p>My shop, in my pocket. The name, the logo and every ready picture, and how to use them.</p>
      <div class="links"><a href="#name">Name</a><a href="#logo">Logo</a><a href="#colours">Colours</a><a href="#pictures">Pictures</a><a href="#print">Print</a><a href="#files">Which file where</a></div></div>
    <div class="scene">${scene}</div>
  </div></div>
  ${mouth(C.teal, '#0E655E', C.yellow)}
</header>

<section class="band" id="name"><div class="in">
  <h2>Decide the name before you print</h2>
  <p class="lead">Two other Ethiopian apps sit right beside “Suqe”. Everything here is drawn with the name I advise, and all of it can be drawn again with another one in a few seconds.</p>
  <div class="names">${names.map(([b, kind, head, text]) => `<div class="${kind}"><div class="logo">${picture(lockup(b, kind === 'pick' ? { tile: ON_YELLOW } : {}), `${b.name} ${b.rest}`.trim())}</div><div><h3>${head}</h3><p>${text}</p></div></div>`).join('')}</div>
</div></section>

<section class="band story"><div class="in">
  <div class="art">${story}</div>
  <div><h2 class="am">ከሱቅ በደረቴ እስከ ሱቄ በኪሴ</h2>
    <p>Many big traders began with a tray on the chest: needles, pins, buttons. People call it ሱቅ በደረቴ, “a shop on my chest”.</p>
    <p>ሱቄ በኪሴ says the next line of that story. The shop that began on the chest is now in the pocket.</p></div>
</div></section>

<section class="band" id="logo"><div class="in">
  <h2>An awning is the flap of a pocket</h2>
  <p class="lead">The top half says shop. The bottom half says pocket. Together they say the name, even to somebody who cannot read it.</p>
  <div class="sum"><div class="flap">${flap}</div><span>+</span><div>${cloth}</div><span>=</span><div>${box(mark(), 'The icon')}</div></div>
  <div class="on">
    <figure><div style="background:#fff;box-shadow:inset 0 0 0 1px var(--rule)">${picture(lockup(brand), full)}</div><figcaption>On white</figcaption></figure>
    <figure><div style="background:${C.teal}">${picture(lockup(brand, { ink: C.white }), full)}</div><figcaption>On green, or any dark ground</figcaption></figure>
    <figure><div style="background:${C.yellow}">${picture(lockup(brand, { tile: ON_YELLOW }), full)}</div><figcaption>On yellow</figcaption></figure>
    <figure><div style="background:#fff;box-shadow:inset 0 0 0 1px var(--rule)">${box(markOneInk('#000'), 'The mark in one ink')}</div><figcaption>One ink, for a stamp</figcaption></figure>
  </div>
  <div class="rules">
    <div><h3>Leave room around it</h3><p class="lead" style="margin:8px 0 18px;font-size:16px">Keep a gap of a quarter of the icon on every side. Under 1 cm wide, use the small icon without stitches.</p>
      <div class="space"><svg viewBox="0 0 ${lockup(brand).width + 24} 72" role="img" aria-label="The logo with clear space around it"><rect x=".5" y=".5" width="${lockup(brand).width + 23}" height="71" rx="4" fill="none" stroke="#9AABA8" stroke-dasharray="3 2.4" stroke-width=".7"/><g transform="translate(12 12)">${lockup(brand).art}</g></svg></div></div>
    <div><h3>What spoils it</h3><div class="wrong" style="margin-top:14px">${wrong.map(([art, text]) => `<figure><div>${art}</div><figcaption>${text}</figcaption></figure>`).join('')}</div></div>
  </div>
</div></section>

<section class="band" id="colours" style="padding-top:0"><div class="in">
  <h2>Two colours do the work</h2>
  <p class="lead">Yellow and green, with white between them. From across the street, that is what people will know us by. Give a printer these exact numbers.</p>
  <div class="fields" style="border-radius:22px;overflow:hidden;box-shadow:inset 0 0 0 1px var(--rule)">${fields.map(([name, hex, ink, text, share]) => `<div style="flex:${share} 1 0;background:${hex};color:${ink}"><b>${name}</b><code>${hex}</code><span>${text}</span></div>`).join('')}</div>
  <div class="pairs">${pairs.map(([ground, ink, am, text]) => `<div><p class="am" style="background:${ground};color:${ink};${ground === C.white ? 'box-shadow:inset 0 0 0 1px var(--rule)' : ''}">${am}</p><figcaption>${text} (${contrast(ground, ink)} to 1)</figcaption></div>`).join('')}</div>
</div></section>

<section class="band type"><div class="in">
  <div><h2>Heavy for the question, plain for the answer</h2><p class="big am" style="margin-top:26px">ዱቤ ረስተው ያውቃሉ?</p></div>
  <div><p class="plain am">ማን፣ ስንት፣ መቼ እንደሚከፍል ሱቄ ያስታውስዎታል።</p>
    <p class="lead" style="font-size:16px">Headlines: Noto Sans Ethiopic Black. Text: Regular. English uses Noto Sans. It is the app’s own letter, and it is <a href="https://fonts.google.com/noto/specimen/Noto+Sans+Ethiopic" style="color:inherit">free to download</a>.</p></div>
</div></section>

<section class="band" id="pictures"><div class="in">
  <h2>Every picture is a shop in a pocket</h2>
  <p class="lead">Four parts, always in this order. Keep them and people will know it is us before they read a word.</p>
  <div class="how"><div class="pin"><img src="${posts[1][1]}" width="720" height="900" alt="${alt['2-dube']}"><i style="left:46%;top:4%">1</i><i style="left:5%;top:24%">2</i><i style="left:5%;top:60%">3</i><i style="left:46%;top:90%">4</i></div>
    <ol><li><i>1</i><div><h3>The awning</h3><p>Nine stripes along the top. Never leave it out.</p></div></li>
      <li><i>2</i><div><h3>One question</h3><p>A worry the owner has today, in six words or fewer.</p></div></li>
      <li><i>3</i><div><h3>The proof</h3><p>A real screen from the app. Use the demo shop, never a customer’s numbers.</p></div></li>
      <li><i>4</i><div><h3>The pocket</h3><p>Our name on the left, the offer on the right.</p></div></li></ol></div>
  <div class="posts">${posts.map(([name, src]) => `<figure><img src="${src}" width="720" height="900" loading="lazy" alt="${alt[name] || name}"><figcaption>${name.split('-')[0]}. ${say[name] || name}</figcaption></figure>`).join('')}</div>
  <h3 style="margin-top:52px">First frames for TikTok videos</h3>
  <div class="reel" tabindex="0" aria-label="Five video covers">${videos.map(([name, src]) => `<figure><img src="${src}" width="480" height="854" loading="lazy" alt="Video cover ${name.split('-')[0]}"></figure>`).join('')}</div>
  <div class="wide"><figure><img src="${pages['facebook-cover']}" width="1100" height="483" loading="lazy" alt="Facebook cover"><figcaption>Facebook page cover</figcaption></figure>
    <figure><img class="round" src="${pages['profile-picture']}" width="1100" height="1100" loading="lazy" alt="Profile picture"><figcaption style="text-align:center">Profile picture, as it is cut to a circle</figcaption></figure></div>
</div></section>

<section class="band" id="print" style="padding-top:0"><div class="in">
  <h2>On the street</h2>
  <p class="lead">Flyer, two window stickers and a card. The phone, Telegram and web address are blank until you have them.</p>
  <div class="print">
    <figure><img src="${prints['flyer-a5-1']}" loading="lazy" alt="Flyer, front"><figcaption>A5 flyer, front</figcaption></figure>
    <figure><img src="${prints['flyer-a5-2']}" loading="lazy" alt="Flyer, back"><figcaption>A5 flyer, back</figcaption></figure>
    <figure><img src="${prints['sticker-founding-shop-10cm-1']}" loading="lazy" alt="Round sticker for the first shops" style="border-radius:50%"><figcaption>For the first shops, 10&nbsp;cm</figcaption></figure>
    <figure><img src="${prints['sticker-window-15cm-1']}" loading="lazy" alt="Window sticker: we send proformas by Telegram"><figcaption>“We send proformas by Telegram”, 15&nbsp;cm</figcaption></figure>
    <figure><img src="${prints['card-9x5cm-1']}" loading="lazy" alt="Card, front"><figcaption>Card, front</figcaption></figure>
    <figure><img src="${prints['card-9x5cm-2']}" loading="lazy" alt="Card, back"><figcaption>Card, back</figcaption></figure>
    <p class="note"><b>Do not print yet.</b> First the name, then the web address, your phone and your Telegram. Then these files are drawn again with everything filled in.</p>
  </div>
</div></section>

<section class="band" style="padding-top:0"><div class="in">
  <h2>We talk like a clever young relative</h2>
  <p class="lead">Polite, quick, never talking down. Shop words, not computer words.</p>
  <div class="talk"><div><h3>Say</h3><ul class="am"><li>ኢንተርኔት ባይኖርም ይሠራል</li><li>ደረሰኝ (የሽያጭ መዝገብ)</li><li>3 ወር በነጻ</li><li>ደብተሩን አይተዉት፤ ሁለቱንም ይሞክሩ</li></ul></div>
    <div class="no"><h3>Do not say</h3><ul class="am"><li>ኦፍላይን ሞድ አለው</li><li>የታክስ ደረሰኝ</li><li>ሁልጊዜ ነጻ</li><li>ደብተር ያለፈበት ነው</li></ul></div></div>
</div></section>

<section class="band" id="files" style="padding-top:0"><div class="in">
  <h2>Which file where</h2>
  <table>${files.map(([where, file]) => `<tr><td>${where}</td><td>${file}</td></tr>`).join('')}</table>
</div></section>

<footer class="foot band">${mouth(C.teal, '#0E655E', C.yellow)}
  <div class="in"><div class="logo">${picture(lockup(brand, { ink: C.white }), full)}</div>
  <p>The app screens show a made-up demo shop. The name still has to be checked at the Ethiopian Intellectual Property Authority.</p></div>
</footer>
`;
  const file = path.join(out, 'index.html');
  fs.writeFileSync(file, html);
  return [file, ...fs.readdirSync(images).map((f) => path.join(images, f))];
};
