import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {Script} from 'node:vm';

const script = new Script(await readFile(new URL('../web/nest-push.js', import.meta.url), 'utf8'));
const origin = 'https://nest.example.org';
const root = origin + '/';
const payload = {cloudgate: true, title: 'Private title', body: 'Private body', url: 'https://other.invalid/'};

function worker(windows = []) {
  const listeners = new Map();
  const calls = [];
  const self = {
    location: {origin},
    addEventListener: (name, handler) => listeners.set(name, handler),
    registration: {
      async showNotification(title, options) { calls.push({title, ...options}); },
    },
    clients: {
      async matchAll(options) {
        assert.deepEqual({...options}, {type: 'window', includeUncontrolled: true});
        return windows;
      },
      async openWindow(url) { calls.push(url); },
    },
  };
  script.runInNewContext({self, URL});
  assert.deepEqual([...listeners.keys()].sort(), ['notificationclick', 'push']);
  async function dispatch(name, event) {
    let work;
    listeners.get(name)({...event, waitUntil(promise) { work = promise; }});
    assert.equal(typeof work?.then, 'function');
    await work;
  }
  const click = () => dispatch('notificationclick', {
    notification: {data: payload, close() { calls.push('closed'); }},
  });
  return {calls, dispatch, click};
}

test('push always shows the same generic alert, including for empty or malformed data', async () => {
  for (const data of [null, {json: () => payload}, {json() { throw new Error('bad data'); }}]) {
    const {dispatch, calls} = worker();
    await dispatch('push', {data});
    assert.deepEqual(calls, [{
      title: 'Nest', body: 'You have a new notification.', icon: '/nest.webp', tag: 'nest-update',
    }]);
  }
});

test('click focuses an existing planner without reloading it', async () => {
  let focused = false;
  const {click, calls} = worker([{url: root, async focus() { focused = true; }}]);
  await click();
  assert.equal(focused, true);
  assert.deepEqual(calls, ['closed']);
});

test('click ignores links, other pages, callbacks and embedded windows', async () => {
  const focused = [];
  const windows = [
    {url: payload.url}, {url: root + 'other'}, {url: root + '?callback=1'},
    {url: root + '#invite'}, {url: root, frameType: 'nested'},
  ].map(client => ({...client, async focus() { focused.push(client.url); }}));
  const {click, calls} = worker(windows);
  await click();
  assert.deepEqual(focused, []);
  assert.deepEqual(calls, ['closed', root]);
});

test('click opens the planner if a matching tab disappears before focus', async () => {
  const {click, calls} = worker([{url: root, async focus() { throw new Error('closed'); }}]);
  await click();
  assert.deepEqual(calls, ['closed', root]);
});
