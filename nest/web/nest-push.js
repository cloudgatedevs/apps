const root = new URL('/', self.location.origin).href;
const tag = 'nest-update';

// No auth, links or alert contents in the worker. Cloudgate sends a wake-up,
// not a receipt. While asleep, count arrivals since the last account sync.
let badgeQueue = Promise.resolve(), lastCount = 0;
function badge(count) {
  if (!self.navigator?.setAppBadge) return Promise.resolve();
  badgeQueue = badgeQueue.then(async () => {
    let cache;
    const key = root + 'nest-alerts/badge';
    try {
      cache = await self.caches.open('nest-badge-v1');
      if (count === undefined) {
        const saved = await cache.match(key);
        if (saved) {
          const n = Number(await saved.text());
          if (Number.isSafeInteger(n) && n >= 0) lastCount = n;
        }
      }
    } catch { /* Private browsing may only have memory. */ }
    lastCount = Math.min(count ?? lastCount + 1, 2147483647);
    try {
      if (lastCount) await cache?.put(key, new Response(String(lastCount)));
      else await cache?.delete(key);
    } catch { /* A badge is still useful when storage is full. */ }
    if (lastCount) await self.navigator.setAppBadge(lastCount);
    else await self.navigator.clearAppBadge();
  }).catch(() => {});
  return badgeQueue;
}

const isPlanner = c => c && (c.url === root || c.url === root + '#/') &&
  c.frameType !== 'nested' && c.frameType !== 'auxiliary';

self.addEventListener('message', event => {
  const n = event.data?.count;
  if (event.origin === self.location.origin && isPlanner(event.source) &&
      event.data?.type === 'nest-badge' && Number.isInteger(n) && n >= 0 && n <= 2147483647) {
    event.waitUntil(badge(n));
  }
});

async function planners() {
  try {
    const windows = await self.clients.matchAll({type:'window', includeUncontrolled:true});
    return windows.filter(isPlanner);
  } catch { return []; }
}

async function showAlert() {
  // Use the platform's installed-app launch path on cold start where supported.
  // Keep a warm planner on notificationclick to preserve its in-memory session.
  const open = await planners();
  const options = {body:'You have a new notification.',icon:'/nest.webp',tag};
  if (!open.length) options.navigate = root;
  await self.registration.showNotification('Nest', options);
}

self.addEventListener('push', event => {
  event.waitUntil(Promise.all([showAlert(), badge()]));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(openPlanner());
});

// matchAll is ordered by recent focus, so a Safari tab can be first. Ask
// candidate windows only about display mode, never their account or URL.
function installed(client) {
  if (typeof MessageChannel === 'undefined' || !client.postMessage) return false;
  return new Promise(resolve => {
    const channel = new MessageChannel();
    const timer = setTimeout(() => done(false), 180);
    function done(value) {
      clearTimeout(timer);
      channel.port1.close();
      resolve(value);
    }
    channel.port1.onmessage = e => done(e.data === true);
    try { client.postMessage('nest-display-mode', [channel.port2]); }
    catch { done(false); }
  });
}

async function openPlanner() {
  const windows = await planners();
  if (windows.length > 1) {
    const preferred = (await Promise.all(windows.map(installed))).indexOf(true);
    if (preferred > 0) windows.unshift(...windows.splice(preferred, 1));
  }
  for (const planner of windows) {
    try {
      return await planner.focus();
    } catch {
      // The tab may have closed since matchAll.
    }
  }
  return self.clients.openWindow(root);
}
