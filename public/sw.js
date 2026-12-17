/*
 * NeighborMart service worker — deliberately simple, update-aggressive:
 * - Precache the app shell essentials + offline page on install,
 *   fetched with cache:'no-store' so a stale HTTP cache can never
 *   seed the new cache with the old index.html.
 * - Navigations: network-first with cache:'no-store' (the HTML shell
 *   must always be the newest deploy; hashed assets carry the
 *   caching), falling back to the cached shell / offline page.
 * - Same-origin static assets (hashed JS/CSS, icons): cache-first.
 * - Cross-origin (Firebase, Cloudinary): network only.
 * - On activate: purge old caches, claim clients, and if this SW
 *   replaced an older version, navigate open windows once so a page
 *   already running the old bundle reloads onto the new one instead
 *   of showing the previous deploy until some later visit.
 * SW_VERSION is stamped at build time (git hash + build time) by the
 * sw-version-stamp plugin in vite.config.ts — placeholder below.
 */
const SW_VERSION = '__SW_VERSION__'
const SHELL_CACHE = `${SW_VERSION}-shell`
const SHELL_URLS = ['/', '/offline.html', '/manifest.webmanifest', '/icon-192.png', '/favicon.svg']

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches
      .open(SHELL_CACHE)
      .then((cache) =>
        Promise.all(
          SHELL_URLS.map((url) =>
            fetch(url, { cache: 'no-store' }).then((response) => {
              if (response.ok) return cache.put(url, response)
            }),
          ),
        ),
      )
      .then(() => self.skipWaiting()),
  )
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const keys = await caches.keys()
      const oldKeys = keys.filter((k) => !k.startsWith(SW_VERSION))
      await Promise.all(oldKeys.map((k) => caches.delete(k)))
      await self.clients.claim()
      // Replaced an older version while a page is open: reload it once
      // onto the new shell. First-ever install has no old cache, so
      // no reload happens then.
      if (oldKeys.length > 0) {
        const windows = await self.clients.matchAll({ type: 'window' })
        await Promise.all(
          windows.map((client) => client.navigate(client.url).catch(() => {})),
        )
      }
    })(),
  )
})

self.addEventListener('fetch', (event) => {
  const { request } = event
  if (request.method !== 'GET') return
  const url = new URL(request.url)
  if (url.origin !== self.location.origin) return

  if (request.mode === 'navigate') {
    event.respondWith(
      fetch(request, { cache: 'no-store' })
        .then((response) => {
          const copy = response.clone()
          caches.open(SHELL_CACHE).then((cache) => cache.put('/', copy))
          return response
        })
        .catch(async () => {
          const cache = await caches.open(SHELL_CACHE)
          return (await cache.match('/')) ?? (await cache.match('/offline.html'))
        }),
    )
    return
  }

  event.respondWith(
    caches.match(request).then(
      (cached) =>
        cached ??
        fetch(request).then((response) => {
          if (response.ok) {
            const copy = response.clone()
            caches.open(SHELL_CACHE).then((cache) => cache.put(request, copy))
          }
          return response
        }),
    ),
  )
})
