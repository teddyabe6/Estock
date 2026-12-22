#!/usr/bin/env node
/**
 * The guide as a PDF in each language, to pass on in Telegram, to print, or
 * to read where there is no internet.
 *
 *   node scripts/guide/pdf.js --address suqe.example.et --out-dir guides
 *
 * It prints the site's own /guide/all, so start the web first
 * (`npm run build && npm start` in web/).
 *
 * Options: --site URL         where the web is running (http://localhost:3000)
 *          --address HOST     what the guide tells people to type on a
 *                             computer: the live site's address
 *          --out-dir DIR      default "guides"
 *          --language am|en   one language (both by default)
 */

const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const { options } = require('../videos/lib');

const NAMES = { am: 'የአጠቃቀም መመሪያ', en: 'How to use Suqe' };

async function main() {
  const opts = options(process.argv.slice(2));
  const site = new URL(opts.site || 'http://localhost:3000');
  const address = opts.address || site.host;
  const out = path.resolve(opts['out-dir'] || 'guides');
  fs.mkdirSync(out, { recursive: true });

  const browser = await chromium.launch();
  try {
    await Promise.all((opts.language ? [opts.language] : ['am', 'en']).map(async (language) => {
      const page = await browser.newPage({ viewport: { width: 900, height: 1200 } });
      // As if it were asked for at the live address, which the guide names.
      await page.route((url) => url.pathname === '/guide/all', (route) => route.continue({
        headers: { ...route.request().headers(), 'x-forwarded-host': address },
      }));
      await page.goto(`${site.origin}/guide/all?lang=${language}`, { waitUntil: 'networkidle' });
      // A picture is fetched when it comes into view; paper needs them all.
      const missing = await page.evaluate(async () => {
        const pictures = [...document.images];
        const ready = () => Promise.all(pictures.map((picture) => picture.decode().catch(() => null)));
        for (const picture of pictures) picture.loading = 'eager';
        await ready();
        await document.fonts.ready;
        const lost = pictures.filter((picture) => !picture.naturalWidth).map((picture) => picture.src);
        // Chrome puts a WebP into a PDF unpacked and a JPEG as it is: a third
        // of the size, for people who pay for every megabyte.
        const canvas = document.createElement('canvas');
        for (const picture of pictures) {
          if (!picture.naturalWidth) continue;
          canvas.width = picture.naturalWidth;
          canvas.height = picture.naturalHeight;
          canvas.getContext('2d').drawImage(picture, 0, 0);
          picture.src = canvas.toDataURL('image/jpeg', 0.85);
        }
        await ready();
        return lost;
      });
      if (missing.length) throw new Error(`Pictures that did not load:\n${missing.join('\n')}`);
      const file = path.join(out, `suqe-guide-${language}.pdf`);
      await page.pdf({
        path: file,
        // Half of A4: still easy to read on a phone, where most will open it,
        // and it fills a sheet of A4 or prints two to one.
        format: 'A5',
        scale: 0.85,
        printBackground: true,
        outline: true,
        tagged: true,
        margin: { top: '11mm', bottom: '14mm', left: '11mm', right: '11mm' },
        displayHeaderFooter: true,
        headerTemplate: '<span></span>',
        footerTemplate: `<div style="width:100%;padding:0 11mm;display:flex;justify-content:space-between;
          font:8px 'Noto Sans Ethiopic','Noto Sans',sans-serif;color:#667085">
          <span>${NAMES[language]} · ${address}</span><span class="pageNumber"></span></div>`,
      });
      process.stdout.write(`${file} (${(fs.statSync(file).size / 1024 / 1024).toFixed(1)} MB)\n`);
      await page.close();
    }));
  } finally {
    await browser.close();
  }
}

main().catch((error) => {
  process.stderr.write(`${error.stack}\n`);
  process.exit(1);
});
