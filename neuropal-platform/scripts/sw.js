// The app's service worker (scope /app/): the app opens without a connection,
// the calming steps above all. scripts/build-sw.mjs puts the list of this
// build's files in front of it as BUILD and writes it to out/app/sw.js.
//
//   - Only this site's own files. Answers of a NeuroPal server never come
//     through here, whatever address it has: they belong to the account, and
//     lib/neuropal/offline.ts keeps those.
//   - One version at a time: pages and their scripts come from the same build.
//     A new version is loaded beside it and waits until the person says so
//     (components/app/common/Updates.tsx) or the last tab is closed.
/* global BUILD */
const CACHE = `np-app-${BUILD.version}`;
const SHELL = new Set(BUILD.shell);
const LATER = new Set(BUILD.later);

// Past the browser's own cache: yesterday's page would name yesterday's scripts.
// (What is in _next/static has its contents in its name.)
const fresh = (path) => new Request(path, { cache: path.includes("/_next/static/") ? "default" : "reload" });

self.addEventListener("install", (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      await cache.addAll(BUILD.shell.map(fresh));
    })(),
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) if (name.startsWith("np-app-") && name !== CACHE) await caches.delete(name);
      await self.clients.claim();
    })(),
  );
});

self.addEventListener("message", (event) => {
  if (event.data === "take-over") self.skipWaiting();
  // Reading fonts and KaTeX: useful offline, too big to hold up the first visit.
  if (event.data === "fetch-the-rest") {
    event.waitUntil(
      (async () => {
        const cache = await caches.open(CACHE);
        for (const path of LATER) if (!(await cache.match(path))) await cache.add(fresh(path)).catch(() => undefined);
      })(),
    );
  }
});

/** The file of this build an address stands for: pages have ?doc=…, their data ?_rsc=…. */
function fileOf(url) {
  if (SHELL.has(url.pathname) || LATER.has(url.pathname)) return url.pathname;
  const folder = `${url.pathname.replace(/\/+$/, "")}/`;
  return SHELL.has(folder) ? folder : null;
}

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  const path = fileOf(url);
  if (path === null || (request.mode === "navigate" && !path.startsWith(`${BUILD.base}/app/`))) return;
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      const saved = await cache.match(path);
      if (saved) return saved;
      const answer = await fetch(LATER.has(path) ? fresh(path) : request);
      if (answer.ok) event.waitUntil(cache.put(path, answer.clone()));
      return answer;
    })(),
  );
});
