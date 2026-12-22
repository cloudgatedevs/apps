import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { createWebPush } from '../shop/src/webPush.js';

const apps = ['shop', 'pos', 'booking', 'jobs', 'courses', 'events'];
const read = name => readFile(new URL('../' + name, import.meta.url), 'utf8');
const json = async name => JSON.parse(await read(name));

test('each standalone app ships its catalogued version, worker and install assets', async () => {
  const catalog = (await json('apps.json')).apps;
  for (const app of [...apps, 'field-notes']) {
    const entry = catalog.find(item => item.id === app);
    assert.deepEqual(entry, await json(app + '/template.json'));
    assert.equal(entry.version, (await json(app + '/package.json')).version);
    assert.equal(entry.version, (await json(app + '/package-lock.json')).packages[''].version);
    assert.ok(entry.tags.includes('web-push'));
    assert.ok(entry.tags.includes('pwa'));
    const manifest = await json(app + '/public/manifest.webmanifest');
    assert.equal(manifest.display, 'standalone');
    assert.equal(manifest.start_url, '/');
    for (const size of [192, 512]) {
      const icon = manifest.icons.find(icon => icon.sizes === size + 'x' + size);
      assert.ok(icon.src.startsWith('/'));
      const file = await readFile(new URL('../' + app + '/public' + icon.src, import.meta.url));
      assert.equal(file.readUInt32BE(16), size);
      assert.equal(file.readUInt32BE(20), size);
    }
    if (app === 'field-notes') continue;
    for (const path of ['public/sw.js', 'src/webPush.js', 'src/Inbox.jsx']) {
      assert.equal(await read(app + '/' + path), await read('shop/' + path),
        'Resync ' + app + '/' + path + ' with node tools/sync-web-push.mjs');
    }
  }
});

test('an opted-in account never leaks its subscription to the next user and logout revokes immediately', async t => {
  const storage = new Map();
  const apiUrl = 'https://api.example.invalid';
  const calls = [];
  let id = '10', subscription = null, device = 0, configured = true;
  const newKey = () => createECDH('prime256v1').generateKeys().toString('base64url');
  let publicKey = newKey();
  const manager = {
    async getSubscription() { return subscription; },
    async subscribe({ userVisibleOnly, applicationServerKey }) {
      assert.equal(userVisibleOnly, true);
      assert.equal(subscription, null);
      const endpoint = 'https://fcm.googleapis.com/wp/test-' + ++device;
      subscription = {
        options: { applicationServerKey: applicationServerKey.buffer },
        toJSON: () => ({ endpoint, keys: { auth: 'fixture', p256dh: 'fixture' } }),
        unsubscribe: async () => { subscription = null; return true; },
      };
      return subscription;
    },
  };
  const registration = { pushManager: manager };
  const globals = {
    localStorage: { getItem: key => storage.get(key) ?? null, setItem: (key, val) => storage.set(key, val), removeItem: key => storage.delete(key) },
    navigator: { serviceWorker: { getRegistration: async () => registration } },
    PushManager: class {}, isSecureContext: true,
    Notification: { permission: 'granted' }, location: { hostname: 'shop.example.invalid' },
  };
  for (const [key, value] of Object.entries(globals)) {
    const descriptor = Object.getOwnPropertyDescriptor(globalThis, key);
    Object.defineProperty(globalThis, key, { value, configurable: true });
    t.after(() => descriptor ? Object.defineProperty(globalThis, key, descriptor) : delete globalThis[key]);
  }
  const client = {
    config: { apiUrl },
    auth: { getUser: () => ({ id }), tenancyName: 'demo', authHeader: () => ({ Authorization: 'Bearer fixture-' + id }) },
    resolveAppIdentity: async () => ({ environment: 'production', webAppId: 'shop' }),
    request: async (path, { body }) => {
      assert.equal(body.environment, 'prod');
      assert.equal(body.appId, 'shop.example.invalid');
      calls.push([id, path.split('/').at(-1)]);
      return path.endsWith('status') ? { configured, publicKey } : { registered: true };
    },
  };
  const revoke = t.mock.method(globalThis, 'fetch', async () => ({ ok: true }));
  const alerts = createWebPush(client, async () => registration);
  await alerts.check(id, false);
  assert.equal(calls.length, 0);
  const ready = await alerts.check(id);
  assert.equal(subscription, null, 'browser permission alone must not enroll the user');
  await alerts.enable(id, ready.key);
  assert.equal(device, 1);
  publicKey = newKey();
  await alerts.check(id, false);
  assert.equal(device, 2);
  assert.deepEqual(calls.slice(-2), [['10', 'unregister'], ['10', 'register']]);
  id = '20';
  await alerts.check(id, false);
  assert.equal(subscription, null);
  assert.equal(calls.at(-1)[0], '10', 'account changes only unsubscribe in the browser');
  configured = false;
  assert.equal((await alerts.check(id)).key, undefined);
  configured = true;
  await alerts.enable(id, (await alerts.check(id)).key);
  alerts.beforeLogout();
  id = '';
  assert.equal(subscription, null);
  assert.equal(revoke.mock.callCount(), 1);
  const [url, request] = revoke.mock.calls[0].arguments;
  assert.equal(url, apiUrl + '/api/idp/demo/notifications/push/unregister');
  assert.equal(request.keepalive, true);
  assert.equal(request.redirect, 'error');
  assert.equal(request.headers.Authorization, 'Bearer fixture-20');
  assert.equal(JSON.parse(request.body).subscription.endpoint, 'https://fcm.googleapis.com/wp/test-3');
  await alerts.check(id, false);
  assert.equal(storage.size, 0);
  id = '20';
  await alerts.check(id, false);
  assert.equal(subscription, null, 'signing back in requires fresh opt-in');
});
