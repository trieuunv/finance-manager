/* Data/notification payloads are handled once here; do not also import Firebase's auto-display handler. */
self.addEventListener('push', (event) => {
  event.waitUntil((async () => {
    let data;
    try { data = event.data.json().data; } catch (_) { return; }
    if (!data || !/^[a-f0-9]{64}$/.test(data.eventKey || '') || typeof data.userId !== 'string') return;
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const visible = windows.filter(client => client.visibilityState === 'visible');
    if (visible.length) {
      visible.forEach(client => client.postMessage({ type: 'FINANCE_NOTIFICATION_FOREGROUND', data }));
      return;
    }
    await self.registration.showNotification('Finance Manager', {
      body: 'Bạn có lời nhắc mới. Mở ứng dụng để xem chi tiết.',
      tag: data.eventKey, renotify: false, data,
    });
  })());
});
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  event.waitUntil((async () => {
    const data = event.notification.data;
    if (!data || !/^[a-f0-9]{64}$/.test(data.eventKey || '')) return;
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    const client = windows.find(window => new URL(window.url).origin === self.location.origin);
    if (client) {
      client.postMessage({ type: 'FINANCE_NOTIFICATION_OPEN', data });
      await client.focus();
    } else {
      const url = new URL('/', self.location.origin);
      url.hash = `notification=${encodeURIComponent(JSON.stringify(data))}`;
      await self.clients.openWindow(url.toString());
    }
  })());
});
