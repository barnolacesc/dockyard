// Dockyard Mobile Companion — Web Push fallback for browsers without Declarative Web Push.

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));

function workstreamID(value) {
  return typeof value === 'string' && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value)
    ? value.toLowerCase() : null;
}

self.addEventListener('push', event => {
  let payload;
  try {
    payload = event.data?.json();
  } catch {
    payload = { body: event.data?.text() };
  }
  // Always show a visible notification, even if an old sender supplied bad data.
  const text = value => typeof value === 'string' ? value.trim() : '';
  const content = payload?.notification || payload;
  event.waitUntil(self.registration.showNotification(text(content?.title) || 'Dockyard', {
    body: text(content?.body),
    icon: '/icon-192.png',
    badge: '/icon-192.png',
    tag: text(content?.tag) || 'dockyard-alert',
    data: { workstreamId: workstreamID(payload?.workstreamId) }
  }));
});

async function openCompanion(id) {
  // Build our own same-origin path. Older notifications used /#task-<uuid>.
  const target = new URL(id ? '/#task/' + id : '/', self.location.origin);
  const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
  for (const client of clients) {
    if (!client.url || !client.focus) continue;
    try {
      const page = new URL(client.url);
      if (page.origin !== target.origin || !['/', '/index.html'].includes(page.pathname)) continue;
      await client.focus();
      if (id) client.postMessage({ type: 'dockyard_open_workstream', workstreamId: id });
      return;
    } catch {
      // A suspended client can disappear while iOS is bringing it to the front.
    }
  }
  await self.clients.openWindow(target.href);
}

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil(openCompanion(workstreamID(event.notification.data?.workstreamId)));
});
