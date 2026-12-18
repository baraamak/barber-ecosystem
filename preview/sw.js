// Network-only: never cache customer data, tokens or authenticated requests.
self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil((async () => {
  for (const key of await caches.keys()) if (key.startsWith('barber-ecosystem-')) await caches.delete(key);
  await self.clients.claim();
})()));
self.addEventListener('fetch', event => {
  if (event.request.mode !== 'navigate' || new URL(event.request.url).origin !== self.location.origin) return;
  event.respondWith(fetch(event.request).catch(() => new Response('<!doctype html><html lang="ar" dir="rtl"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>غير متصل</title><body style="background:#121311;color:#f6f2e8;font:18px Tahoma,Arial;padding:32px"><h1>لا يوجد اتصال بالإنترنت</h1><p>اتصل بالإنترنت ثم أعد المحاولة. لا يمكن حفظ حجوزات جديدة دون اتصال.</p><button onclick="location.reload()">إعادة المحاولة</button></body></html>', {status:503,headers:{'Content-Type':'text/html;charset=utf-8','Cache-Control':'no-store'}})));
});
