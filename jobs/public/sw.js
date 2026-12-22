// Never display or open content supplied in an incoming message. Personal
// details are available only after the app has checked the IdP session.
self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

self.addEventListener('push', event => {
  event.waitUntil(self.registration.showNotification('New update', {
    body: 'Open the app to review.', icon: '/push-icon-192.png', tag: 'cloudgate-inbox',
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const inbox = new URL('/account/inbox', self.location.origin).href;
    const adminInbox = new URL('/admin/inbox', self.location.origin).href;
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const open = windows.find(client => client.url === inbox || client.url === adminInbox);
    if (open) {
      open.postMessage({ type: 'REFRESH_INBOX' });
      return open.focus();
    }
    // Leave carts, checkout, unfinished sales and other work untouched.
    return self.clients.openWindow(inbox);
  })());
});
