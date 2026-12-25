// Reading along with a test: what is on the page, where some words stand, how
// to turn and wait. For the checks that have the reader open.
import { until, WEB } from "./lib.mjs";

const HERE = 'iframe.np-frame:not([aria-hidden="true"])';

/** The chapter in view: its element and its document. */
export async function chapter(page, ms = 15000) {
  const el = await page.waitForSelector(HERE, { timeout: ms });
  return { el, frame: await el.contentFrame() };
}

/** Open a document and wait for its page. */
export async function show(page, doc, more = "") {
  await page.goto(`${WEB}/app/read/?doc=${doc}${more}`);
  await chapter(page);
}

// (runs inside the chapter) every word in view, in reading order
const WORDS = () => {
  const out = [];
  // (the neighbouring pages reach into the margins, where the reader cuts them off)
  const pad = parseFloat(getComputedStyle(document.body).paddingLeft) - 4;
  const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
  for (let n = walk.nextNode(); n; n = walk.nextNode()) {
    if (!n.data.trim() || n.parentElement.closest("[data-np-ui], style, script, .katex")) continue;
    const r = document.createRange();
    r.selectNodeContents(n);
    const all = r.getBoundingClientRect();
    if (!all.width || all.right <= 0 || all.left >= innerWidth || all.bottom <= 0 || all.top >= innerHeight) continue;
    for (const m of n.data.matchAll(/\S+/g)) {
      r.setStart(n, m.index);
      r.setEnd(n, m.index + m[0].length);
      const b = r.getClientRects()[0];
      if (b && b.left >= pad && b.left < innerWidth - pad && b.bottom > 1 && b.top < innerHeight - 1) out.push(m[0]);
    }
  }
  return out;
};

export async function words(page) {
  const { frame } = await chapter(page);
  return frame.evaluate(WORDS);
}

/** Something that changes with every page, words or not. */
export async function pageMark(page) {
  const { el, frame } = await chapter(page);
  const [title, list] = [await el.getAttribute("title"), await frame.evaluate(WORDS)];
  return `${title}|${list.slice(0, 8).join(" ")}|${list.length}`;
}

/** Do something and wait until another page is there. */
export async function turning(page, act, ms = 6000) {
  const before = await pageMark(page);
  await act();
  return until(async () => {
    const now = await pageMark(page).catch(() => before);
    return now !== before ? now : null;
  }, ms, 60);
}

/** Where these words stand in the window, or null when they aren't in view. */
export async function boxOf(page, text) {
  const { el, frame } = await chapter(page);
  const inner = await frame.evaluate((text) => {
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
      const i = n.data.indexOf(text);
      if (i < 0 || n.parentElement.closest("[data-np-ui]")) continue;
      const r = document.createRange();
      r.setStart(n, i);
      r.setEnd(n, i + text.length);
      const rects = [...r.getClientRects()];
      const a = rects[0];
      const z = rects[rects.length - 1];
      if (a && a.left > 0 && z.right < innerWidth && a.top > 0 && z.bottom < innerHeight) return { x1: a.left, y1: a.top + a.height / 2, x2: z.right, y2: z.top + z.height / 2 };
    }
    return null;
  }, text);
  if (!inner) return null;
  const o = await el.boundingBox();
  return { x1: o.x + inner.x1, y1: o.y + inner.y1, x2: o.x + inner.x2, y2: o.y + inner.y2 };
}

/** Select words with the mouse, as one drag. */
export async function select(page, text) {
  const b = await boxOf(page, text);
  if (!b) throw new Error(`“${text}” is not on this page`);
  await page.mouse.move(b.x1 + 1, b.y1);
  await page.mouse.down();
  await page.mouse.move((b.x1 + b.x2) / 2, (b.y1 + b.y2) / 2, { steps: 4 });
  await page.mouse.move(b.x2 - 1, b.y2, { steps: 4 });
  await page.mouse.up();
}

/** A few words that stand together inside one paragraph of this page. */
export async function phrase(page, from = 20, count = 3) {
  const { frame } = await chapter(page);
  return frame.evaluate(
    ({ from, count }) => {
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      const r = document.createRange();
      for (let n = walk.nextNode(); n; n = walk.nextNode()) {
        const ms = [...n.data.matchAll(/\S+/g)];
        for (let i = 0; i + count <= ms.length; i++) {
          const last = ms[i + count - 1];
          r.setStart(n, ms[i].index);
          r.setEnd(n, last.index + last[0].length);
          const rects = [...r.getClientRects()];
          // (on one line, well inside the page)
          if (rects.length !== 1 || rects[0].left < 20 || rects[0].right > innerWidth - 20 || rects[0].top < 60 || rects[0].bottom > innerHeight - 60) continue;
          if (from-- > 0) continue;
          return n.data.slice(ms[i].index, last.index + last[0].length);
        }
      }
      return null;
    },
    { from, count },
  );
}

/** "Page 12 of 700, …" as the line under the page says it. */
export const where = (page) => page.getByRole("button", { name: /^Page \S+ of/ }).first().getAttribute("aria-label");
export const pageNumber = async (page) => Number(/^Page (\S+) of/.exec((await where(page)) ?? "")?.[1]);

/** The colours painted in the chapter in view. */
export async function painted(page) {
  const { frame } = await chapter(page);
  return frame.evaluate(() => {
    const names = ["yellow", "green", "blue", "pink"];
    if (globalThis.CSS?.highlights) return names.filter((n) => (CSS.highlights.get(`np-${n}`)?.size ?? 0) > 0);
    return names.filter((n) => document.querySelector(`.np-box.np-${n}`));
  });
}
