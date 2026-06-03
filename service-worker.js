/* ============================================================
   Service Worker — CRM SAVE Water Solutions (PWA)
   Estratégia SEGURA:
   - Network-first para a navegação (sempre busca a versão mais
     nova quando online; cai no cache só offline).
   - Cache-first para assets estáticos same-origin (ícones, etc).
   - NUNCA intercepta APIs do Supabase (cross-origin) nem POST,
     para não cachear dados nem segredos.
   Para forçar atualização do app, suba a versão do CACHE abaixo.
   ============================================================ */
const CACHE = 'crm-save-v1';
const SHELL = [
  './',
  './index.html',
  './manifest.json',
  './icon-192.png',
  './icon-512.png',
  './apple-touch-icon.png',
  './favicon.png'
];

self.addEventListener('install', (e) => {
  self.skipWaiting();
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).catch(() => {}));
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (e) => {
  const req = e.request;
  const url = new URL(req.url);

  // Só lida com GET same-origin. Deixa Supabase/CDN/POST passarem direto.
  if (req.method !== 'GET' || url.origin !== self.location.origin) return;

  // App/navegação: network-first (garante atualização quando online).
  if (req.mode === 'navigate' || url.pathname.endsWith('/index.html') || url.pathname.endsWith('/')) {
    e.respondWith(
      fetch(req)
        .then((r) => {
          const copy = r.clone();
          caches.open(CACHE).then((c) => c.put(req, copy));
          return r;
        })
        .catch(() => caches.match(req).then((m) => m || caches.match('./index.html')))
    );
    return;
  }

  // Assets estáticos: cache-first.
  e.respondWith(
    caches.match(req).then((m) =>
      m || fetch(req).then((r) => {
        const copy = r.clone();
        caches.open(CACHE).then((c) => c.put(req, copy));
        return r;
      }).catch(() => m)
    )
  );
});
