// Two small servers (the app's and the book's: a book must only reach the
// second) and pages with the reading surface in them.
import { readFileSync } from "node:fs";
import http from "node:http";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import * as pw from "playwright";

const pkg = join(dirname(fileURLToPath(import.meta.url)), "..");
export const BROWSERS = (process.env.BROWSERS || "chromium,webkit,firefox").split(",");

const HARNESS = `<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head>
<body style="margin:0;background:#888"><div id="page" style="position:fixed;inset:0"></div>
<script type="module">
import { PageView } from "/page/host.js";
window.events = [];
window.chapters = [];
window.requests = [];
window.mount = (options) => {
  window.view = new PageView(document.getElementById("page"), (e) => {
    window.events.push(e);
    if (e.type === "need" && window.chapters[e.chapter]) setTimeout(() => window.view.receive({ type: "chapter", index: e.chapter, ...window.chapters[e.chapter] }), window.delay || 0);
  }, options);
};
window.last = (type) => window.events.filter((e) => e.type === type).at(-1);
window.PageView = PageView;
window.up = true;
</script></body></html>`;

const PNG = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPj/HwADBwIAMCbHYQAAAABJRU5ErkJggg==", "base64");
const svg = (w, h) => `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}"><rect width="100%" height="100%" fill="#4a7"/></svg>`;

export async function servers() {
  const hits = [];
  const app = http.createServer((req, res) => {
    const path = new URL(req.url, "http://x").pathname;
    if (path === "/") return res.writeHead(200, { "content-type": "text/html" }).end(HARNESS);
    if (path === "/native.html") return res.writeHead(200, { "content-type": "text/html" }).end(readFileSync(join(pkg, "page/native.html")));
    if (path === "/favicon.ico") return res.writeHead(204).end();
    if (/^\/assets\/[\w-]+\.(js|css)$/.test(path)) return res.writeHead(200, { "content-type": path.endsWith("css") ? "text/css" : "text/javascript" }).end(readFileSync(join(pkg, path)));
    if (/^\/(page|src)\/[\w-]+\.js$/.test(path)) return res.writeHead(200, { "content-type": "text/javascript" }).end(readFileSync(join(pkg, path)));
    hits.push(`app ${path}`);
    return res.writeHead(404).end();
  });
  const api = http.createServer((req, res) => {
    const path = new URL(req.url, "http://x").pathname;
    hits.push(`api ${path}`);
    if (path.endsWith("book.css")) return res.writeHead(200, { "content-type": "text/css" }).end("p{text-align:justify;text-indent:1.2em;margin:0;font-family:serif;color:#123}h1{text-align:center;page-break-before:always}.c{text-align:center}body{margin:5%;padding:3em;max-width:30em;height:100%}");
    if (path.endsWith("tall.svg")) return setTimeout(() => res.writeHead(200, { "content-type": "image/svg+xml" }).end(svg(600, 1400)), 250);
    if (path.endsWith(".svg")) return res.writeHead(200, { "content-type": "image/svg+xml" }).end(svg(300, 200));
    if (path.endsWith(".png")) return res.writeHead(200, { "content-type": "image/png" }).end(PNG);
    return res.writeHead(404).end();
  });
  const listen = (s) => new Promise((ok) => s.listen(0, "127.0.0.1", () => ok(`http://127.0.0.1:${s.address().port}`)));
  const [appUrl, apiUrl] = [await listen(app), await listen(api)];
  return { appUrl, apiUrl, hits, close: () => (app.closeAllConnections(), api.closeAllConnections(), app.close(), api.close()) };
}

let seed = 11;
const rnd = (n) => (seed = (seed * 48271) % 2147483647) % n;
const WORDS = "the photon pair leaves crystal along two paths whose angles depend on wavelength and temperature so a detector must gate each arrival with care before correlation becomes visible above accidental coincidences light noise measured field quantum state amplitude".split(" ");
export function sentence(n) {
  const w = Array.from({ length: n }, () => WORDS[rnd(WORDS.length)]);
  w[0] = w[0][0].toUpperCase() + w[0].slice(1);
  return `${w.join(" ")}.`;
}
export const paragraph = () => Array.from({ length: 2 + rnd(5) }, () => sentence(5 + rnd(22))).join(" ");
export const textChapter = (n, heading = "") => ({
  kind: "text",
  title: heading || "Part",
  heading,
  blocks: Array.from({ length: n }, (_, i) => (i % 9 === 0 ? { kind: "heading", text: `${i + 1} Section on light` } : { kind: "text", text: paragraph() })),
});
export const epubChapter = (apiUrl, body, dir = "") => ({
  kind: "epub",
  title: "Chapter",
  base: `${apiUrl}/documents/1/epub/ticket/OEBPS/`,
  xhtml: `<?xml version="1.0" encoding="utf-8"?><!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en"${dir ? ` dir="${dir}"` : ""}><head><title/><link rel="stylesheet" href="book.css"/></head><body>${body}</body></html>`,
});

export async function open(browser, url, { width = 390, height = 780, touch = true, scale = 1 } = {}) {
  const context = await browser.newContext({ viewport: { width, height }, hasTouch: touch, deviceScaleFactor: scale });
  const page = await context.newPage();
  page.faults = [];
  page.on("pageerror", (e) => page.faults.push(String(e)));
  await page.goto(url);
  return page;
}

export const launch = (name) => pw[name].launch();

export const COLOURS = { background: "#FAFAF7", text: "#1A1A1A", dim: "#505058", link: "#1B5EA8", accent: "#1B5EA8", accentInk: "#FFFFFF", desk: "#D8D8D4" };

/** Mount the page with these chapters and wait until the first one shows. */
export async function read(page, chapters, { settings = {}, look = {}, at = { chapter: 0 }, options = {}, insets = { top: 44, bottom: 48 } } = {}) {
  await page.waitForFunction(() => window.up);
  await page.evaluate(
    ({ chapters, settings, look, at, options, insets }) => {
      window.chapters = chapters;
      window.mount(options);
      window.view.receive({ type: "style", settings, look, insets });
      window.view.receive({ type: "open", chapters: chapters.length, at });
    },
    { chapters, settings, look: { colours: COLOURS, ...look }, at, options, insets },
  );
  await page.waitForFunction(() => window.last("page"), null, { timeout: 15000 });
  await page.waitForTimeout(80);
}

export const say = (page, m) => page.evaluate((m) => window.view.receive(m), m);
export const lastPage = (page) => page.evaluate(() => window.last("page"));
export const eventsOf = (page, type) => page.evaluate((t) => window.events.filter((e) => e.type === t), type);

/** The chapter's own window (tests may look inside; the app can't). */
export async function inside(page, chapter) {
  const handle = await page.evaluateHandle((c) => window.view.frames.get(c).el, chapter);
  return handle.asElement().contentFrame();
}

/** Wait for the next "page" event after doing something. */
export async function after(page, act, check = () => true, timeout = 6000) {
  const n = (await eventsOf(page, "page")).length;
  await act();
  const t0 = Date.now();
  for (;;) {
    const list = await eventsOf(page, "page");
    const hit = list.slice(n).reverse().find(check);
    if (hit) return hit;
    if (Date.now() - t0 > timeout) throw new Error(`no page event (${JSON.stringify(list.slice(-2))})`);
    await page.waitForTimeout(20);
  }
}

/**
 * A finger on the page: down at the first point, along the others, up at the
 * last. Synthetic, because no browser driver can drag a finger in all three.
 */
export const finger = (frame, points, { hold = 0, id = 7, step = 16, up = "pointerup" } = {}) =>
  frame.evaluate(
    async ({ points, hold, id, step, up }) => {
      const fire = (type, [x, y]) => {
        const target = document.elementFromPoint(x, y) || document.body;
        target.dispatchEvent(new PointerEvent(type, { bubbles: true, cancelable: true, pointerId: id, pointerType: "touch", isPrimary: true, clientX: x, clientY: y }));
      };
      const wait = (ms) => new Promise((ok) => setTimeout(ok, ms));
      fire("pointerdown", points[0]);
      if (hold) await wait(hold);
      for (const p of points.slice(1)) {
        await wait(step);
        fire("pointermove", p);
      }
      if (up) fire(up, points.at(-1));
    },
    { points, hold, id, step, up },
  );
export const line = (from, to, n = 8) => Array.from({ length: n + 1 }, (_, i) => [from[0] + ((to[0] - from[0]) * i) / n, from[1] + ((to[1] - from[1]) * i) / n]);
