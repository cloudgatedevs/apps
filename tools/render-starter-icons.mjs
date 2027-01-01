// Regenerate the artwork used by the Cloudgate starter picker.
// Uses Shop's existing Playwright and Chromium. No web server is needed.
import { createRequire } from 'node:module';
import { readFile, writeFile } from 'node:fs/promises';
const { chromium } = createRequire(new URL('../shop/package.json', import.meta.url))('playwright');
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 192, height: 192 }, offline: true });
  await page.route('**/*', route => route.abort());
  for (const id of ['nest', 'field-notes', 'shop', 'pos']) {
    const dir = new URL('../' + id + '/', import.meta.url);
    const source = await readFile(new URL('icon.svg', dir), 'utf8');
    const image = await page.evaluate(async src => {
      const img = new Image();
      img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(src);
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = 192;
      canvas.getContext('2d').drawImage(img, 0, 0, 192, 192);
      return canvas.toDataURL('image/png').split(',')[1];
    }, source);
    await writeFile(new URL('icon.png', dir), Buffer.from(image, 'base64'));
  }
} finally {
  await browser.close();
}
