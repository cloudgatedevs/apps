// Run from the repository root after installing the apps' dependencies and Playwright Chromium.
// Exercise the shipped bundles, SDK, routing and service workers with no live IdP or push provider.
import assert from 'node:assert/strict';
import { createECDH, randomBytes, randomUUID } from 'node:crypto';
import { mkdtemp, rm } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const apps = ['booking', 'courses', 'events', 'jobs', 'pos', 'shop'];
const repo = fileURLToPath(new URL('../', import.meta.url));
const { chromium } = createRequire(join(repo, 'shop/package.json'))('playwright');
const api = 'https://api.example.invalid';
const webAppId = '12345678-1234-4234-8234-123456789abc';
const scope = { platform: 'web', appId: 'localhost', environment: 'sbx' };
const publicKey = () => createECDH('prime256v1').generateKeys().toString('base64url');

async function startPreview(app, outDir) {
  const root = join(repo, app);
  process.chdir(root); // Tailwind's content paths are relative to each app.
  const { build, preview } = createRequire(join(root, 'package.json'))('vite');
  const env = {
    VITE_CLOUDGATE_API_URL: 'https://gateway.example.invalid', VITE_CLOUDGATE_API_PROJECT: app,
    VITE_CLOUDGATE_API_ENV: 'sbx', VITE_CLOUDGATE_WEB_APP_ID: webAppId,
    VITE_IDP_BASE_URL: 'https://hub.example.invalid', VITE_IDP_API_URL: api, VITE_IDP_TENANCY_NAME: app,
  };
  const config = {
    root, envDir: false, envPrefix: [], logLevel: 'error',
    define: Object.fromEntries(Object.entries(env).map(([key, value]) => ['import.meta.env.' + key, JSON.stringify(value)])),
    build: { outDir, emptyOutDir: false },
    preview: { host: '127.0.0.1', port: 0, strictPort: false, proxy: {} },
  };
  await build(config);
  return preview(config);
}

// Keep the browser's permission and subscription across reloads, independently of app storage.
function mockPush({ subscription, vapid }) {
  Object.defineProperty(Notification, 'permission', { get: () => sessionStorage.permission || 'default' });
  Notification.requestPermission = async () => {
    if (!navigator.userActivation.isActive) throw new Error('Permission requires a user gesture');
    return sessionStorage.permission = 'granted';
  };
  const current = () => sessionStorage.subscribed ? {
    options: { applicationServerKey: Uint8Array.from(vapid).buffer },
    toJSON: () => ({ ...subscription, expirationTime: null }),
    unsubscribe: async () => { sessionStorage.removeItem('subscribed'); return true; },
  } : null;
  PushManager.prototype.getSubscription = async () => current();
  PushManager.prototype.subscribe = async ({ userVisibleOnly, applicationServerKey }) => {
    if (!userVisibleOnly || Notification.permission !== 'granted' || sessionStorage.subscribed ||
        String([...applicationServerKey]) !== String(vapid)) throw new Error('Invalid subscription request');
    sessionStorage.subscribed = 'yes';
    return current();
  };
}

// Dispatch into the real installed worker, without relying on OS notification UI.
async function simulatePush() {
  const payload = { title: 'Private details', body: 'Private details', url: 'https://untrusted.invalid/' };
  let shown, opened;
  self.registration.showNotification = async (title, options) => { shown = { title, ...options }; };
  self.clients.matchAll = async () => []; // No open inbox when the user clicks.
  self.clients.openWindow = async url => { opened = url; };
  async function dispatch(type, fields) {
    const promises = [];
    self.dispatchEvent(Object.assign(new Event(type), fields, { waitUntil: work => promises.push(work) }));
    await Promise.all(promises);
  }
  await dispatch('push', { data: { json: () => payload } });
  await dispatch('notificationclick', { notification: { data: payload, close() {} } });
  return { shown, opened };
}

async function checkInbox(context, app, origin) {
  const key = publicKey();
  const subscription = {
    endpoint: 'https://fcm.googleapis.com/wp/mock-' + randomUUID(),
    keys: { p256dh: publicKey(), auth: randomBytes(16).toString('base64url') },
  };
  await context.addInitScript(mockPush, { subscription, vapid: [...Buffer.from(key, 'base64url')] });
  const claims = { sub: '1', exp: Math.floor(Date.now() / 1000) + 3600 };
  const token = 'e30.' + Buffer.from(JSON.stringify(claims)).toString('base64url') + '.test';
  const { appSettings } = createRequire(import.meta.url)(join(repo, app, 'template.json'));
  const item = { id: randomUUID(), title: app + ' inbox message', body: 'Private details', isRead: false };
  const errors = [], push = [], reads = [];
  await context.route('**/*', route => {
    const request = route.request(), url = new URL(request.url());
    const reply = json => route.fulfill({ json });
    if (url.origin === origin) {
      if (url.pathname === '/cg-analytics.json') return reply({ webAppId, isProduction: false });
      return route.continue();
    }
    const prefix = '/api/idp/' + app + '/';
    if (url.origin !== api || !url.pathname.startsWith(prefix)) return route.abort();
    const path = url.pathname.slice(prefix.length);
    if (path === 'website') return reply({ values: appSettings, revision: webAppId, allowSelfRegistration: false });
    if (request.headers().authorization !== 'Bearer ' + token) {
      errors.push('Missing or invalid bearer on ' + path);
      return route.fulfill({ status: 401, json: {} });
    }
    if (path === 'profile') return reply({ id: 1, role: 'User', name: 'Test', isEmailConfirmed: true, rolePermissions: [] });
    if (path === 'notifications/list') return reply({ items: [item], totalCount: 1 });
    if (path === 'notifications/read') {
      reads.push(request.postDataJSON());
      item.isRead = true;
      return reply({});
    }
    if (path.startsWith('notifications/push/')) {
      const action = path.split('/').pop();
      push.push({ action, body: request.postDataJSON() });
      if (action === 'status') return reply({ configured: true, publicKey: key });
      if (action === 'register') return reply({ registered: true });
      if (action === 'unregister') return reply({ unregistered: true });
    }
    errors.push('Unexpected IdP request ' + path);
    return route.fulfill({ status: 404, json: {} });
  });
  const page = await context.newPage();
  page.setDefaultTimeout(10000);
  page.on('pageerror', error => errors.push(error.message));
  const button = name => page.getByRole('button', { name, exact: true });
  const enable = button('Turn on alerts'), disable = button('Turn off alerts');
  const status = { action: 'status', body: scope };
  const register = { action: 'register', body: { ...scope, subscription } };
  try {
    await page.goto(origin + '/account/inbox?access_token=' + token + '&expires_in=3600');
    await page.getByRole('heading', { name: item.title }).waitFor();
    await enable.waitFor();
    assert.equal(page.url(), origin + '/account/inbox');
    assert.equal(await page.evaluate(() => Notification.permission), 'default');
    assert.deepEqual(push, [status]);
    await page.waitForFunction(() => navigator.serviceWorker.controller?.state === 'activated');
    assert.equal(await page.evaluate(() => navigator.serviceWorker.controller.scriptURL), origin + '/sw.js');
    await page.getByText('Unread', { exact: true }).waitFor();
    await button('Mark as read').click();
    await page.getByText('Unread', { exact: true }).waitFor({ state: 'hidden' });
    assert.deepEqual(reads, [{ id: item.id, environment: 'sbx' }]);
    await enable.click();
    await disable.waitFor();
    assert.deepEqual(push, [status, register]);
    await page.reload();
    await disable.waitFor();
    assert.deepEqual(push, [status, register, status, register], 'Renew only after explicit opt-in');
    const worker = context.serviceWorkers().find(w => w.url() === origin + '/sw.js');
    const { shown, opened } = await worker.evaluate(simulatePush);
    assert.equal(shown.title, 'New update');
    assert.equal(shown.body, 'Open the app to review.');
    assert.equal(opened, origin + '/account/inbox');
    await disable.click();
    await enable.waitFor();
    assert.deepEqual(push.slice(4), [{ action: 'unregister', body: register.body }, status]);
    assert.equal(await page.evaluate(async () => (await navigator.serviceWorker.ready).pushManager.getSubscription()), null);
    await page.reload();
    await enable.waitFor();
    assert.deepEqual(push.slice(6), [status], 'Opt-out survives reload even with permission granted');
    assert.deepEqual(errors, []);
  } catch (error) {
    console.error(app, errors, await page.locator('body').innerText().catch(() => ''));
    throw error;
  }
}

const cwd = process.cwd();
const directory = await mkdtemp(join(tmpdir(), 'cloudgate-web-push-'));
let browser;
try {
  browser = await chromium.launch({ channel: process.env.PLAYWRIGHT_CHANNEL });
  for (const app of apps) {
    const server = await startPreview(app, join(directory, app));
    const context = await browser.newContext();
    try {
      await checkInbox(context, app, 'http://localhost:' + server.httpServer.address().port);
      console.log(app + ' inbox and Web Push passed');
    } finally {
      await context.close();
      await server.close();
    }
  }
} finally {
  process.chdir(cwd);
  await browser?.close();
  await rm(directory, { recursive: true, force: true });
}
