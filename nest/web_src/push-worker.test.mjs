import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {Script} from 'node:vm';

const script = new Script(await readFile(new URL('../web/nest-push.js', import.meta.url), 'utf8'));
const origin = 'https://nest.example.org';
const root = origin + '/';
const payload = {cloudgate: true, title: 'Private title', body: 'Private body', url: 'https://other.invalid/'};

function worker(windows = [], env = {}) {
  const listeners = new Map();
  const calls = [];
  const self = {
    location: {origin}, ...env,
    addEventListener: (name, handler) => listeners.set(name, handler),
    registration: {
      async showNotification(title, options) { calls.push({title, ...options}); },
    },
    clients: {
      async matchAll(options) {
        assert.deepEqual({...options}, {type: 'window', includeUncontrolled: true});
        if (windows instanceof Error) throw windows;
        return windows;
      },
      async openWindow(url) { calls.push(url); },
    },
  };
  script.runInNewContext({self, URL, Response, MessageChannel, setTimeout, clearTimeout});
  assert.deepEqual([...listeners.keys()].sort(), ['message','notificationclick', 'push']);
  async function dispatch(name, event) {
    let work;
    listeners.get(name)({...event, waitUntil(promise) { work = promise; }});
    if (name !== 'message') assert.equal(typeof work?.then, 'function');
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
      title: 'Nest', body: 'You have a new notification.', icon: '/nest.webp', tag: 'nest-update', navigate: root,
    }]);
  }
});

test('installed planner wins over an earlier browser tab without a reload', async () => {
  const seen=[];
  const client = (name,standalone) => ({
    url: name==='web' ? root : root+'#/',
    postMessage(message,[port]) {
      assert.equal(message,'nest-display-mode');
      port.postMessage(standalone);
      port.close();
    },
    async focus(){seen.push(name);},
  });
  const w = worker([client('web',false), client('installed',true)]);
  await w.dispatch('push',{});
  assert.equal(w.calls[0].navigate,undefined);
  await w.click();
  assert.deepEqual(seen,['installed']);
  assert.equal(w.calls.length,2);
});

test('cold start and failed enumeration open only the installed app root',async()=>{
  const manifest=JSON.parse(await readFile(new URL('../web/manifest.json',import.meta.url),'utf8'));
  assert.equal(manifest.display,'standalone');
  assert.equal(manifest.launch_handler.client_mode,'focus-existing');
  for (const key of ['start_url','scope','id']) assert.equal(new URL(manifest[key],root).href,root);
  for(const clients of [[],new Error('missing clients')]) {
    const w=worker(clients);
    await w.dispatch('push',{data:{json:()=>payload}});
    assert.equal(w.calls[0].navigate,root);
    await w.click();
    assert.deepEqual(w.calls.slice(1),['closed',root]);
  }
});

test('one closed matching tab does not divert a second warm client',async()=>{
  let focused=0;
  const w=worker([{url:root,async focus(){throw Error('closed');}},
    {url:root+'#/',async focus(){focused++;}}]);
  await w.click();
  assert.equal(focused,1);
  assert.deepEqual(w.calls,['closed']);
});

test('account sync corrects the badge, parallel arrivals serialize, zero clears across restarts',async()=>{
  const badges=[], saved=new Map();
  const env={
    navigator:{setAppBadge:async n=>badges.push(n),clearAppBadge:async()=>badges.push(0)},
    caches:{async open(){return {
      async put(k,r){saved.set(k,await r.text());},
      async match(k){if(saved.has(k))return new Response(saved.get(k));},
      async delete(k){saved.delete(k);},
    };}},
  };
  const sync=(w,count,ctx={})=>w.dispatch('message',{
    origin,source:{url:root,frameType:'top-level'},data:{type:'nest-badge',count},...ctx,
  });
  const a=worker([],env);
  for (const n of [-1,1.2,'2',null,2147483648]) await sync(a,n);
  await sync(a,1,{origin:'https://elsewhere.invalid'});
  await sync(a,1,{source:{url:root,frameType:'nested'}});
  await sync(a,1,{source:{url:root+'?callback=1'}});
  assert.deepEqual(badges,[]);
  await sync(a,5);
  const b=worker([],env);
  await Promise.all([b.dispatch('push',{}),b.dispatch('push',{})]);
  assert.deepEqual([...saved.values()],['7']);
  await sync(b,2);
  await sync(b,0);
  assert.equal(saved.size,0);
  await worker([],env).dispatch('push',{});
  assert.deepEqual(badges,[5,6,7,2,0,1]);
});

test('storage or OS badge refusal does not suppress delivery or opening',async()=>{
  const w=worker([],{caches:{open(){throw Error('denied');}},
    navigator:{async setAppBadge(){throw Error('denied');}}});
  await w.dispatch('push',{});
  await w.click();
  assert.equal(w.calls[0].title,'Nest');
  assert.equal(w.calls.at(-1),root);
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
