// Render the live Explore illustration and wordmark in the store's 11:5 card.
import { chromium } from 'playwright';
import { createServer } from 'vite';

for (const key of Object.keys(process.env)) if (key.startsWith('VITE_')) delete process.env[key];
const server = await createServer({
  envFile: false,
  logLevel: 'warn',
  server: { host: '127.0.0.1', port: 3212, hmr: false },
});
let browser;
try {
  await server.listen();
  const origin = server.resolvedUrls.local[0];
  browser = await chromium.launch({ channel: process.env.PLAYWRIGHT_CHANNEL || undefined });
  const page = await browser.newPage({
    colorScheme: 'light', reducedMotion: 'reduce',
    viewport: { width: 1320, height: 600 },
  });
  await page.route('**/*', route => route.request().url().startsWith(origin) ? route.continue() : route.abort());
  await page.goto(origin);
  await page.locator('.feature .landscape').waitFor();
  await page.addStyleTag({ content: `
    .feature .landscape { position: fixed; inset: 0; height: 100vh; border-radius: 0; z-index: 5; }
    .brand { position: fixed; bottom: 7%; left: 6%; z-index: 6; color: #fff7d9; font-size: 96px; gap: 20px; }
    .brand svg { width: 108px; height: 108px; }
  ` });
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: 'banner.png', animations: 'disabled' });
} finally {
  await browser?.close();
  await server.close();
}
