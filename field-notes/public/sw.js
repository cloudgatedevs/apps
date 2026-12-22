const CACHE = 'cloudgate-customer-public-v2';
self.addEventListener('install', event => event.waitUntil(caches.open(CACHE).then(cache => cache.addAll(['/offline.html', '/favicon.png']))));
self.addEventListener('activate', event => event.waitUntil(Promise.all([self.clients.claim(), caches.keys().then(keys => Promise.all(keys.filter(key => key.startsWith('cloudgate-customer-public-') && key !== CACHE).map(key => caches.delete(key))))])));
self.addEventListener('message', event => { if (event.data?.type === 'ACTIVATE_UPDATE') self.skipWaiting(); });
// Keep private content and action URLs in the authenticated inbox, even if
// a sender includes them in the payload. The OS only sees this fixed alert.
self.addEventListener('push', event => {
  event.waitUntil(self.registration.showNotification('New update', {
    body: 'Open the app to review.', icon: '/icon-192.png', tag: 'cloudgate-inbox',
  }));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const inbox = new URL('/#account', self.location.origin).href;
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const existing = windows.find(client => client.url === inbox);
    if (existing) {
      existing.postMessage({ type: 'REFRESH_INBOX' });
      return existing.focus();
    }
    return self.clients.openWindow(inbox);
  })());
});
self.addEventListener('fetch', event => {
  const request = event.request, url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin || request.headers.has('Authorization')) return;
  if (request.mode === 'navigate') {
    // Never cache account pages, login callbacks, API responses or personalized HTML.
    event.respondWith(fetch(request).catch(() => caches.match('/offline.html')));
  } else if (/^\/assets\/[a-zA-Z0-9_.-]+\.(js|css|woff2|svg|png|webp)$/.test(url.pathname)) {
    event.respondWith(caches.open(CACHE).then(async cache => {
      const cached = await cache.match(request); if (cached) return cached;
      const response = await fetch(request); if (response.ok && response.type === 'basic') await cache.put(request, response.clone()); return response;
    }));
  }
});
