import assert from 'node:assert/strict';
import { createECDH } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { runInNewContext } from 'node:vm';

async function checkWorker(origin) {
  const handlers = {};
  let shown, opened;
  const self = {
    location: { origin },
    addEventListener: (name, handler) => { handlers[name] = handler; },
    registration: { showNotification: (title, options) => { shown = { title, ...options }; } },
    clients: { matchAll: () => [], openWindow: url => { opened = url; } },
  };
  runInNewContext(await readFile('public/sw.js', 'utf8'), { self, URL });
  const payload = { title: 'Private', body: 'Private', url: 'https://untrusted.invalid/' };
  let result;
  const waitUntil = work => { result = work; };
  handlers.push({ data: { json: () => payload }, waitUntil });
  await result;
  assert.equal(shown.title, 'New update');
  assert.equal(shown.body, 'Open the app to review.');
  handlers.notificationclick({ notification: { data: payload, close() {} }, waitUntil });
  await result;
  assert.equal(opened, origin + '/#account');
}

export async function checkCustomerNotifications(browser, previewOrigin, token) {
  const origin = previewOrigin.replace('127.0.0.1', 'localhost');
  await checkWorker(origin);
  const context = await browser.newContext({ viewport: { width: 320, height: 740 } });
  // Intercept the browser's push manager, including its local persistence.
  // No notification permission or provider connection is needed.
  await context.addInitScript(() => {
    const stored = 'mockPush';
    const mock = ({ bytes, keys, endpoint }) => ({
      options: { applicationServerKey: new Uint8Array(bytes).buffer },
      toJSON: () => ({ endpoint, expirationTime: null, keys }),
      unsubscribe: async () => {
        if (localStorage.mockRemoval === 'reject') throw new Error('Browser could not unsubscribe');
        if (localStorage.mockRemoval === 'inactive') return false;
        localStorage.removeItem(stored);
        return true;
      },
    });
    PushManager.prototype.getSubscription = async () => {
      const value = JSON.parse(localStorage.getItem(stored));
      return value ? mock(value) : null;
    };
    PushManager.prototype.subscribe = async ({ userVisibleOnly, applicationServerKey }) => {
      if (Notification.permission !== 'granted' || !userVisibleOnly) throw new Error('Consent required');
      const encode = bytes => btoa(String.fromCharCode(...bytes)).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
      const pair = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits']);
      const publicKey = await crypto.subtle.exportKey('raw', pair.publicKey);
      const value = {
        bytes: [...applicationServerKey],
        endpoint: 'https://fcm.googleapis.com/wp/mock-' + crypto.randomUUID(),
        keys: { p256dh: encode(new Uint8Array(publicKey)), auth: encode(crypto.getRandomValues(new Uint8Array(16))) },
      };
      localStorage.setItem(stored, JSON.stringify(value));
      return mock(value);
    };
    Object.defineProperty(Notification, 'permission', { get: () => localStorage.mockPermission || 'default' });
    Notification.requestPermission = async () => {
      if (!navigator.userActivation.isActive) throw new Error('Missing user gesture');
      return localStorage.mockPermission = 'granted';
    };
  });
  const calls = [], errors = [];
  const freshKey = () => createECDH('prime256v1').generateKeys().toString('base64url');
  let isRead = false, publicKey = freshKey(), configured = true, failedRegistration = false;
  const scope = { appId: 'localhost', environment: 'sbx', platform: 'web' };
  await context.route('https://api.example.invalid/**', async route => {
    const request = route.request();
    const path = new URL(request.url()).pathname.split('/qa/')[1];
    const reply = (body, status = 200) => route.fulfill({ status, json: body });
    const id = Number(JSON.parse(Buffer.from(request.headers().authorization.split('.')[1], 'base64url')).sub);
    if (path === 'profile') return reply({ id, name: 'Customer ' + id });
    if (path === 'notifications/list') return reply({
      totalCount: 1, items: [{ id: 'item', isRead, title: 'Message for ' + id, body: 'Private details' }],
    });
    if (path === 'notifications/read') { isRead = true; return reply({}); }
    if (path === 'notifications/socket-ticket') return reply({}, 404);
    if (!path.startsWith('notifications/push/')) { errors.push(path); return reply({}, 404); }
    calls.push({ id, path, body: request.postDataJSON() });
    if (path.endsWith('/status')) return reply({ configured, publicKey: configured ? publicKey : null });
    if (path.endsWith('/register')) return failedRegistration ? reply({}, 503) : reply({ registered: true });
    if (path.endsWith('/unregister')) return reply({}, 503); // client must still unsubscribe locally
    errors.push(path);
    return reply({}, 404);
  });
  const page = await context.newPage();
  page.on('pageerror', error => errors.push(error.message));
  page.setDefaultTimeout(8000);
  const button = name => page.getByRole('button', { name, exact: true });
  const enable = button('Turn on alerts'), disable = button('Turn off alerts');
  const subscription = () => page.evaluate(() => JSON.parse(localStorage.getItem('mockPush')));
  const registrations = () => calls.filter(call => call.path.endsWith('/register'));
  try {
    await page.goto(origin + '/?access_token=' + token + '#account');
    await page.getByText('Message for 1').waitFor();
    await enable.waitFor();
    assert.deepEqual(calls, [{ id: 1, path: 'notifications/push/status', body: scope }]);
    assert.equal(await page.evaluate(() => Notification.permission), 'default');
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await button('Mark as read').click();
    await page.getByText('Unread', { exact: true }).waitFor({ state: 'hidden' });
    assert.ok(isRead);
    await enable.click();
    await disable.waitFor();
    const { endpoint, keys, bytes } = await subscription();
    assert.equal(Buffer.from(bytes).toString('base64url'), publicKey);
    assert.deepEqual(registrations()[0].body, { ...scope, subscription: { endpoint, keys } });
    await page.reload();
    await disable.waitFor();
    assert.ok(registrations().length > 1, 'Same account renews a registration');
    assert.equal(registrations().at(-1).body.subscription.endpoint, endpoint);
    publicKey = freshKey();
    await page.reload();
    await disable.waitFor();
    assert.notEqual(registrations().at(-1).body.subscription.endpoint, endpoint, 'Application key rotation');
    assert.equal(Buffer.from((await subscription()).bytes).toString('base64url'), publicKey);
    await disable.click();
    await enable.waitFor();
    assert.equal(await subscription(), null);
    assert.deepEqual(calls.find(call => call.path.endsWith('/unregister')).body, registrations()[0].body);
    failedRegistration = true;
    await enable.click();
    await page.getByText(/Could not update alerts/).waitFor();
    assert.equal(await subscription(), null, 'Failed opt-in leaves no new local subscription');
    failedRegistration = false;
    await enable.click();
    await disable.waitFor();
    // Simulate both server and browser removal failing. Reloading must retry
    // local removal without ever renewing the revoked opt-in.
    const beforeRemoval = registrations().length;
    await page.evaluate(() => localStorage.setItem('mockRemoval', 'reject'));
    await disable.click();
    await page.getByText(/Could not update alerts/).waitFor();
    await page.reload();
    await page.getByText(/Could not turn off browser alerts/).waitFor();
    assert.equal(registrations().length, beforeRemoval);
    assert.ok(await subscription());
    await page.evaluate(() => localStorage.removeItem('mockRemoval'));
    await button('Try again').click();
    await enable.waitFor();
    assert.equal(await subscription(), null);
    assert.equal(registrations().length, beforeRemoval);
    await enable.click();
    await disable.waitFor();
    await page.evaluate(() => localStorage.setItem('mockRemoval', 'inactive'));
    await disable.click();
    await page.getByText(/Could not update alerts/).waitFor();
    await page.evaluate(() => localStorage.removeItem('mockRemoval'));
    const other = Buffer.from(JSON.stringify({ sub: '2', exp: Math.floor(Date.now() / 1000) + 3600 })).toString('base64url');
    await page.goto(origin + '/?access_token=header.' + other + '.test#account');
    await page.getByText('Message for 2').waitFor();
    await enable.waitFor();
    assert.equal(registrations().some(call => call.id === 2), false, 'No automatic enrollment on account switch');
    assert.equal(calls.some(call => call.id === 2 && call.path.endsWith('/unregister')), false, 'No removal with a different account’s credentials');
    assert.equal(await subscription(), null);
    await enable.click();
    await disable.waitFor();
    await button('Sign out').click();
    await button('Sign in').waitFor();
    assert.equal(await subscription(), null, 'Offline unregister must not prevent local cleanup or sign-out');
    assert.ok(calls.some(call => call.id === 2 && call.path.endsWith('/unregister')));
    const beforeLogin = registrations().length;
    await page.goto(origin + '/?access_token=header.' + other + '.test#account');
    await enable.waitFor();
    assert.equal(registrations().length, beforeLogin, 'Sign-in after sign-out requires another opt-in');
    assert.equal(await subscription(), null);
    configured = false;
    await page.goto(origin + '/?access_token=' + token + '#account');
    await page.getByText(/Browser alerts are unavailable/).waitFor();
    assert.equal(await enable.count(), 0);
    assert.deepEqual(errors, []);
    console.log('PASS customer inbox, Web Push opt-in, renewal, key rotation, account separation, sign-out and worker routing');
  } finally { await context.close(); }
}
