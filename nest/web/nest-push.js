// Keep message content and sender-supplied links off the lock screen.
self.addEventListener('push', event => {
  event.waitUntil(self.registration.showNotification('Nest', {
    body: 'You have a new notification.',
    icon: '/nest.webp',
    tag: 'nest-update',
  }));
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(openPlanner());
});

async function openPlanner() {
  const root = new URL('/', self.location.origin).href;
  const windows = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
  // Preserve an open planner's in-memory session. Leave sign-in callbacks alone.
  const planner = windows.find(client =>
    (client.url === root || client.url === root + '#/') && client.frameType !== 'nested');
  if (planner) {
    try {
      return await planner.focus();
    } catch {
      // The tab may have closed since matchAll.
    }
  }
  return self.clients.openWindow(root);
}
