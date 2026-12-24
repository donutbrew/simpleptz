// Simple PTZ — Service Worker
// Caches the app shell for offline use and fast reloads.
// Bump CACHE_VERSION to force a cache refresh after updates.

const CACHE_PREFIX  = 'simpleptz-';
const CACHE_VERSION = 'simpleptz-v21';

const PRECACHE = [
  './',
  './index.html',
  './manifest.json',
  './preview.js?v=21',
];

// Install: cache all app shell files
self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_VERSION)
      .then(cache => cache.addAll(PRECACHE))
      .then(() => self.skipWaiting())
  );
});

// Activate: delete old simpleptz-* caches only — avoids wiping unrelated
// caches from other apps sharing the same origin (e.g. other GitHub Pages
// projects under username.github.io).
self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys().then(keys =>
      Promise.all(
        keys
          .filter(key => key.startsWith(CACHE_PREFIX) && key !== CACHE_VERSION)
          .map(key => caches.delete(key))
      )
    ).then(() => self.clients.claim())
  );
});

// Fetch: serve from cache first, fall back to network
// For navigation requests, always try network first so updates are picked up,
// but fall back to cache if offline.
self.addEventListener('fetch', event => {
  const { request } = event;

  // Leave camera requests and all mutations on the network.
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin ||
      !url.href.startsWith(self.registration.scope) ||
      ['preview', 'ptz'].some(path => url.pathname === new URL(path, self.registration.scope).pathname)) return;

  if (request.mode === 'navigate') {
    // Network-first for page navigations
    event.respondWith(
      fetch(request)
        .then(response => {
          // Cache the original response including its isolation headers.
          if (response.ok) {
            const clone = response.clone();
            event.waitUntil(caches.open(CACHE_VERSION).then(cache => cache.put(request, clone)).catch(() => {}));
          }
          return response;
        })
        .catch(async () => {
          const cache = await caches.open(CACHE_VERSION);
          return (await cache.match(request)) || (await cache.match('./')) || Response.error();
        })
    );
  } else {
    // Cache-first for all other assets (fonts, scripts, etc.)
    event.respondWith(
      caches.match(request).then(cached => {
        if (cached) return cached;
        return fetch(request).then(response => {
          if (response.ok && response.status !== 206) {
            const clone = response.clone();
            event.waitUntil(caches.open(CACHE_VERSION).then(cache => cache.put(request, clone)).catch(() => {}));
          }
          return response;
        });
      })
    );
  }
});