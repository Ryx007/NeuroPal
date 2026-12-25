// The reader, checked in a real browser against a real API:
//   node scripts/qa/dev-api.cjs 4420 --cors http://127.0.0.1:4321 &
//   node scripts/qa/web-reader.mjs --web http://127.0.0.1:4321 --api http://127.0.0.1:4420 --out shots
//   … --browser webkit|firefox   --only marks,voice   (parts run on their own)
// The site must be the built one (npm run build && npm start): opening
// without a connection needs its service worker.
import { API, api, axe, BROWSER, check, documents, finish, fits, launch, open, OUT, part, section, session, sleep, until, WEB } from "./lib.mjs";
import { boxOf, chapter, pageMark, pageNumber, painted, phrase, select, show, turning, where, words } from "./reader.mjs";

const browser = await launch();
const id = await documents();
const { token } = await session();
const BOOK = id("Seven Hundred");
const PLAIN = id("Forty pages");
const PAPER = id("Twelve pages");
const EPUB = id("The Long");
const ITALIAN = id("Fotoni");
const CHROMIUM = BROWSER === "chromium";

const progress = (doc) => api(`/documents/${doc}/progress`, { token }).catch(() => null);
const sync = (doc, items) => api(`/documents/${doc}/annotations/sync`, { token, method: "POST", json: { items } });
const marksOf = async (doc) => (await sync(doc, [])).items.filter((a) => !a.deletedAt);
/** A document nobody has opened or marked. */
async function fresh(doc) {
  const at = new Date().toISOString();
  const list = await marksOf(doc);
  if (list.length) await sync(doc, list.map((a) => ({ ...a, updatedAt: at, deletedAt: at })));
  await api(`/documents/${doc}/progress`, { token, method: "PATCH", json: { progress: 0, lastWordIndex: 0, lastPage: doc === EPUB ? 0 : 1, at: new Date().toISOString() } });
}
const textWords = async (doc) => {
  const t = await api(`/documents/${doc}/text`, { token });
  return (typeof t === "string" ? t : t.text).replace(/\s+/g, " ").trim().split(" ");
};
const pictureShown = async (page) => (await chapter(page)).frame.evaluate(() => [...document.images].some((x) => x.alt === "Two beams crossing" && x.naturalWidth > 0)).catch(() => false);
const button = (page, name) => page.getByRole("button", { name });
const noErrors = (v, what) => check(v.errors.length === 0, `${what}: no errors in the console`, v.errors.slice(0, 3).join(" | "));

await part("text", async () => {
  await fresh(PAPER);
  const v = await open(browser);
  const { page } = v;
  await show(page, PAPER);
  check((await pageNumber(page)) === 1, "a paper opens on page 1", await where(page).catch(String));
  check(/Page 1 of 12/.test(await where(page)), "it has the paper's own 12 pages", await where(page));
  check(await until(async () => (await (await chapter(page)).frame.locator(".katex").count()) > 0, 5000), "its equations are drawn");
  const first = await pageMark(page);
  check(Boolean(await turning(page, () => page.keyboard.press("ArrowRight"))), "the right arrow turns the page");
  check(Boolean(await turning(page, () => page.keyboard.press("PageDown"))), "Page down turns the page");
  await turning(page, () => page.keyboard.press("ArrowLeft"));
  await turning(page, () => page.keyboard.press("PageUp"));
  check((await pageMark(page)) === first, "and back to the first");
  check(Boolean(await turning(page, () => button(page, "Next page").click())), "the button at the edge turns the page");
  const { el } = await chapter(page);
  const box = await el.boundingBox();
  check(Boolean(await turning(page, () => page.mouse.click(box.x + box.width - 12, box.y + box.height / 2))), "a click at the page's edge turns it");
  check(Boolean(await turning(page, () => page.keyboard.press("ArrowRight"))), "and the keys still work with the page itself in focus");

  await turning(page, () => page.keyboard.press("End"));
  check((await pageNumber(page)) === 12, "End goes to the last page", await where(page));
  const back = button(page, /^Back to page/);
  check(await until(() => back.count(), 3000), "and offers the way back");
  await turning(page, () => back.first().click());
  check((await pageNumber(page)) < 5, "which leads back", await where(page));
  await turning(page, () => page.keyboard.press("End"));
  await page.keyboard.press("ArrowRight");
  check(await until(() => page.getByRole("heading", { name: /^You finished/ }).count(), 4000), "after the last page: the document is finished");
  await button(page, "Read again").click();
  check((await until(async () => (await pageNumber(page)) === 1, 4000)) === true, "Read again starts over");
  noErrors(v, "text");
  await v.close();
});

await part("epub", async () => {
  await fresh(EPUB);
  const v = await open(browser);
  const { page } = v;
  const away = [];
  page.on("request", (r) => /:4599/.test(r.url()) && away.push(r.url()));
  await show(page, EPUB);
  check((await words(page)).length === 0 && (await (await chapter(page)).frame.locator("svg").count()) > 0, "a book opens on its cover, a page without words");
  const seen = [];
  const texts = [];
  for (let i = 0; i < 60; i++) {
    if (await page.getByRole("heading", { name: /^You finished/ }).count()) break;
    seen.push(await pageMark(page));
    texts.push((await words(page)).join(" "));
    if (!(await turning(page, () => page.keyboard.press("ArrowRight"), 2500))) break;
  }
  const all = texts.join(" ");
  const heads = ["1. The first light", "2. Counting pairs", "3. The last measurement", "Notes", "4. A trap"];
  const at = heads.map((h) => texts.findIndex((t) => t.includes(h)));
  check(at.every((x, i) => x > (i ? at[i - 1] : 0)), "turning goes through every chapter, over a page without words", at);
  check(await until(() => page.getByRole("heading", { name: /^You finished/ }).count(), 3000), "to the end");
  check(all.includes("zebrafish") && !all.includes("never spoken"), "what the book hides stays hidden", all.slice(0, 80));
  check(away.length === 0, "a chapter that leads elsewhere leads nowhere", away[0]);
  check((await page.title()) !== "broken" && !page.url().includes("4599"), "and its script doesn't run");

  await button(page, "Read again").click();
  check(await until(async () => (await words(page)).length === 0, 4000), "Read again shows the cover");
  await turning(page, () => page.keyboard.press("ArrowRight"));
  check(await until(() => pictureShown(page), 5000), "pictures in the book load");
  const link = await boxOf(page, "the second chapter");
  await turning(page, () => page.mouse.click(link.x1 + 10, link.y1));
  check(await until(async () => (await words(page)).join(" ").includes("This is the later section"), 5000), "a link in the book leads to its place");
  await turning(page, () => button(page, /^Back to page/).first().click());
  check((await words(page)).join(" ").includes("The first light"), "and the way back leads back", (await words(page)).slice(0, 8).join(" "));
  noErrors(v, "EPUB");
  await v.close();
});

await part("place", async () => {
  // A 700-page text, opened far inside.
  const all = await textWords(BOOK);
  const at = 171234;
  await api(`/documents/${BOOK}/progress`, { token, method: "PATCH", json: { progress: at / all.length, lastWordIndex: at, at: new Date().toISOString() } });
  let v = await open(browser);
  await show(v.page, BOOK);
  const inView = async (page, from, count = 4) => {
    const list = (await words(page)).join(" ");
    return list.includes(all.slice(from, from + count).join(" "));
  };
  check(await until(() => inView(v.page, at), 5000), "a 700-page text opens at the saved word", (await words(v.page)).slice(0, 6).join(" "));
  const n = await pageNumber(v.page);
  check(Math.abs(n - (at / all.length) * 700) < 6, "on its page", `${n} of 700, word ${at} of ${all.length}`);
  await v.close();

  // An EPUB: a chapter and a word in it.
  v = await open(browser);
  await show(v.page, EPUB);
  await v.page.keyboard.press("t");
  await v.page.getByRole("button", { name: /^2\. Counting pairs/ }).click();
  await until(async () => (await words(v.page)).join(" ").includes("Counting pairs"), 5000);
  for (let i = 0; i < 2; i++) check(Boolean(await turning(v.page, () => v.page.keyboard.press("ArrowRight"))), "the arrows turn the page beside an open list, too");
  const here = (await words(v.page)).slice(0, 3).join(" ");
  const saved = await until(async () => {
    const p = await progress(EPUB);
    return p?.lastPage === 3 && p.lastWordIndex > 100 ? p : null;
  }, 6000);
  check(Boolean(saved), "an EPUB saves its chapter and word", saved ?? (await progress(EPUB)));
  await v.close();
  v = await open(browser);
  await show(v.page, EPUB);
  check(await until(async () => (await words(v.page)).join(" ").includes(here), 6000), "and opens there on another device", `“${here}”, word ${saved?.lastWordIndex}; in view: ${(await words(v.page)).join(" ").slice(0, 60)}…${(await words(v.page)).join(" ").slice(-60)}`);
  await v.close();

  // The server can't be reached for a while: nothing is lost, nothing old is sent.
  await fresh(PAPER);
  v = await open(browser);
  const { page, context } = v;
  await show(page, PAPER);
  await until(async () => (await pageNumber(page)) === 1, 3000);
  await sleep(500);
  await context.route("**/progress", (r) => r.abort());
  await turning(page, () => page.keyboard.press("End"));
  await sleep(2500);
  check(((await progress(PAPER))?.lastWordIndex ?? 0) < 200, "while saving fails the server has the old place");
  await context.unroute("**/progress");
  check(await until(async () => ((await progress(PAPER))?.lastWordIndex ?? 0) > 4000, 15000), "and gets the new one when it can", (await progress(PAPER))?.lastWordIndex);

  // Reloading in the middle of it: the place is on this device.
  await turning(page, () => page.keyboard.press("Home"));
  for (let i = 0; i < 3; i++) await turning(page, () => page.keyboard.press("ArrowRight"));
  const mark = await pageMark(page);
  await page.reload();
  check(await until(async () => (await pageMark(page).catch(() => "")) === mark, 6000), "a reload comes back to the same page", `${mark} → ${await pageMark(page)}`);
  await turning(page, () => page.keyboard.press("ArrowLeft"));
  await sleep(2000);

  // The page goes in the very moment after a turn, and the server can't be
  // reached: only what was written at once is left.
  const w = await open(browser, { kept: false });
  await show(w.page, PAPER);
  await turning(w.page, () => w.page.keyboard.press("ArrowRight"));
  const there = await pageMark(w.page);
  await turning(w.page, () => w.page.keyboard.press("ArrowLeft"));
  await w.context.route("**/progress", (r) => r.abort());
  await w.page.evaluate(() => {
    window.qaBefore = true;
    addEventListener("message", (e) => e.data?.__npf?.reason === "turn" && setTimeout(() => location.reload()));
  });
  await w.page.keyboard.press("ArrowRight");
  await until(() => w.page.evaluate(() => !window.qaBefore).catch(() => false), 8000);
  check(await until(async () => (await pageMark(w.page).catch(() => "")) === there, 8000), "a page that goes right after a turn comes back to it", `${there} → ${await pageMark(w.page)}`);
  await w.close();

  // Someone reads on elsewhere: the newer place wins, both on opening and on coming back.
  const later = (ms) => new Date(Date.now() + ms).toISOString();
  await api(`/documents/${PAPER}/progress`, { token, method: "PATCH", json: { progress: 0.6, lastWordIndex: 3000, lastPage: 8, at: later(1000) } });
  await page.evaluate(() => {
    Object.defineProperty(document, "visibilityState", { value: "hidden", configurable: true });
    Object.defineProperty(document, "hidden", { value: true, configurable: true });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await sleep(300);
  await page.evaluate(() => {
    delete document.visibilityState;
    delete document.hidden;
    document.dispatchEvent(new Event("visibilitychange"));
  });
  check(await until(async () => [7, 8].includes(await pageNumber(page)), 6000), "coming back shows the newer place of another device", await where(page));
  check(await until(() => button(page, /^Back to page/).count(), 3000), "with the way back to this one's");
  await v.close();

  // The answer comes late, the person has started to read: they stay, and are offered the other place.
  v = await open(browser, { kept: false });
  let hold = true;
  await v.context.route("**/progress", async (r) => {
    if (r.request().method() === "GET" && hold) {
      hold = false;
      await sleep(5000);
    }
    await r.continue();
  });
  await show(v.page, PAPER);
  check((await pageNumber(v.page)) === 1, "without an answer it opens at the beginning");
  await turning(v.page, () => v.page.keyboard.press("ArrowRight"));
  const stayed = await pageMark(v.page);
  check(await until(() => button(v.page, /^Back to page [78]/).count(), 8000), "a late answer is offered, not forced");
  check((await pageMark(v.page)) === stayed, "the page stays where the person is");
  await v.close();
});

await part("marks", async () => {
  await fresh(PAPER);
  const v = await open(browser);
  const { page, context } = v;
  await show(page, PAPER);
  const one = await phrase(page, 6);
  await select(page, one);
  const bar = page.getByRole("toolbar", { name: "Selected words" });
  await bar.waitFor({ timeout: 5000 });
  check(true, "selecting words opens the bar");
  await bar.getByRole("button", { name: "Green" }).click();
  check(await until(async () => (await painted(page)).includes("green"), 3000), "a colour is painted on the page");
  check(await until(async () => (await marksOf(PAPER)).some((a) => a.color === "green" && a.excerpt.includes(one)), 6000), "the server has it", (await marksOf(PAPER)).map((a) => a.excerpt));

  // The highlight opens the same bar: a note, another colour.
  const tap = async () => {
    const b = await boxOf(page, one);
    await page.mouse.click((b.x1 + b.x2) / 2, b.y1);
  };
  await tap();
  const on = page.getByRole("toolbar", { name: "Highlight" });
  await on.waitFor({ timeout: 4000 });
  await on.getByRole("button", { name: "Note", exact: true }).click();
  await page.getByLabel("Your note").fill("Look at this again");
  await page.keyboard.press("Escape");
  check(await until(async () => (await marksOf(PAPER)).some((a) => a.note === "Look at this again"), 6000), "a note is saved, also when its window is closed with Escape");
  await tap();
  await on.getByRole("button", { name: "Pink" }).click();
  check(await until(async () => (await painted(page)).includes("pink") && !(await painted(page)).includes("green"), 3000), "the colour can change");

  await page.keyboard.press("Escape");
  await page.keyboard.press("b");
  const flag = button(page, "Bookmark");
  check(await until(async () => (await flag.getAttribute("aria-pressed")) === "true", 2000), "B marks the page");
  await page.keyboard.press("t");
  await page.getByRole("tab", { name: "Bookmarks" }).click();
  check((await page.getByRole("button", { name: /^Page 1/ }).count()) > 0, "the bookmark is in the list");
  await page.getByRole("tab", { name: "Notes" }).click();
  check((await page.getByText("Look at this again").count()) > 0, "the note is in the list");
  const [file] = await Promise.all([page.waitForEvent("download"), button(page, "Export").click()]);
  const text = await (await import("node:fs/promises")).readFile(await file.path(), "utf8");
  check(text.includes("Look at this again") && text.includes(one), "Export writes them to a file", text.slice(0, 120));

  // Taking it away, and back.
  await button(page, "Remove the highlight").click();
  check(await until(async () => !(await painted(page)).length, 3000), "a highlight can be removed");
  await button(page, "Undo").click();
  check(await until(async () => (await painted(page)).includes("pink"), 3000), "and Undo brings it back");
  await button(page, /^Close/).first().click();

  await page.reload();
  check(await until(async () => (await painted(page).catch(() => [])).includes("pink"), 6000), "it survives a reload");

  // Made on another device meanwhile.
  const all = await textWords(PAPER);
  const at = new Date().toISOString();
  await sync(PAPER, [{ id: crypto.randomUUID(), kind: "highlight", color: "blue", wordStart: 40, wordEnd: 44, excerpt: all.slice(40, 45).join(" "), note: null, page: 1, createdAt: at, updatedAt: at, deletedAt: null }]);
  await page.reload();
  check(await until(async () => (await painted(page).catch(() => [])).includes("blue"), 8000), "a highlight from another device appears");

  // The server is away: it stays here, and goes later.
  await context.route("**/annotations/**", (r) => r.abort());
  const two = await phrase(page, 90);
  await select(page, two);
  await page.getByRole("toolbar", { name: "Selected words" }).getByRole("button", { name: "Yellow" }).click();
  await sleep(1200);
  await page.reload();
  check(await until(async () => (await painted(page).catch(() => [])).includes("yellow"), 6000), "a highlight made while the server is away survives a reload");
  await context.unroute("**/annotations/**");
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  check(await until(async () => (await marksOf(PAPER)).some((a) => a.color === "yellow"), 15000), "and reaches the server afterwards");
  noErrors(v, "marks");
  await v.close();
});

await part("voice", async () => {
  await fresh(PAPER);
  await fresh(EPUB);
  let v = await open(browser);
  let { page } = v;
  const said = () => page.evaluate(() => window.qaSaid().map((x) => x.text));
  await show(page, PAPER);
  await page.keyboard.press(" ");
  const bar = () => page.getByRole("group", { name: "Read aloud" });
  await bar().waitFor({ timeout: 5000 });
  check(await until(async () => (await said()).length > 0, 4000), "the space bar reads aloud");
  check((await said())[0].startsWith((await words(page))[0]), "from the page in view", (await said())[0].slice(0, 40));
  const spoken = async () => (await chapter(page)).frame.evaluate(() => (CSS.highlights?.get("np-word")?.size ?? 0) > 0 || Boolean(document.querySelector(".np-el-on, .np-box.np-word")));
  check(await until(spoken, 3000), "the word that is said is marked");
  await page.evaluate(() => (window.qaSpeed = 12));
  const start = await pageMark(page);
  check(await until(async () => (await pageMark(page)) !== start, 20000), "the page turns with the voice");
  await page.keyboard.press(" ");
  check(await until(() => bar().getByRole("button", { name: "Go on reading aloud" }).count(), 2000), "the space bar pauses");
  const quiet = (await said()).length;
  await sleep(700);
  check((await said()).length === quiet, "and it is quiet");
  // Elsewhere while it reads: the voice stays, one tap leads back.
  await page.evaluate(() => (window.qaSpeed = 1));
  await page.keyboard.press(" ");
  await turning(page, () => page.keyboard.press("End"));
  const back = button(page, "Back to the voice");
  check(await until(() => back.count(), 3000), "looking elsewhere offers the way back to the voice");
  await turning(page, () => back.click());
  check((await pageNumber(page)) < 5, "which leads back", await where(page));
  const word = await phrase(page, 30, 3);
  const box = await boxOf(page, word);
  await page.mouse.click(box.x1 + 6, box.y1);
  check(await until(async () => (await said()).at(-1).startsWith(word), 4000), "a click on a word sends it there", `“${word}”, said: ${(await said()).at(-1).slice(0, 40)}`);

  // Real words per minute: the pace of a voice is learned.
  await page.getByRole("button", { name: /^Speed/ }).click();
  const speed = page.getByRole("dialog", { name: "Speed" });
  const slider = speed.getByRole("slider");
  await slider.focus();
  const rateNow = async () => page.evaluate(() => window.qaSaid().at(-1).rate);
  const before = await rateNow();
  for (let i = 0; i < 8; i++) await slider.press("ArrowRight");
  check(await until(async () => (await rateNow()) > before, 4000), "faster is a faster voice", `${before} → ${await rateNow()}`);
  await page.keyboard.press("Escape");
  await page.evaluate(() => window.dispatchEvent(new Event("np:calm")));
  await sleep(200);
  check((await bar().getByRole("button", { name: "Go on reading aloud" }).count()) > 0, "the calming steps make it quiet");
  noErrors(v, "voice");
  await v.close();

  // Through a whole book: over a cover and a page without words, into the last chapter.
  v = await open(browser);
  page = v.page;
  await show(page, EPUB);
  await page.evaluate(() => {
    window.qaSpeed = 200;
    // A hidden tab draws nothing: the voice must not wait for that.
    window.requestAnimationFrame = () => 0;
  });
  await button(page, "Listen").click();
  const whole = await until(async () => {
    const t = (await said()).join(" ");
    return t.includes("zebrafish") && t.includes("at the end of the book") ? t : null;
  }, 60000, 300);
  check(Boolean(whole), "it reads across every chapter, also in a hidden tab", (await said()).slice(-2).join(" ").slice(0, 120));
  const told = (await said()).join(" ").replace(/\s+/g, " ");
  check(!told.includes("never spoken"), "what the book hides isn't said");
  check(told.includes("The pair is unlikely to part before the mirror"), "words in pieces stay whole, and note numbers aren't read", told.slice(0, 120));
  await v.close();

  // A sleep timer that ends with the chapter.
  await fresh(BOOK);
  v = await open(browser);
  page = v.page;
  await show(page, BOOK);
  await button(page, "Listen").click();
  await page.getByRole("button", { name: /^Sleep timer/ }).click();
  await button(page, "End of chapter").click();
  await page.keyboard.press("Escape");
  const inBook = await textWords(BOOK);
  const second = inBook.findIndex((w, i) => w === "2" && inBook[i + 1] === "Chapter");
  await page.evaluate(() => (window.qaSpeed = 400));
  check(await until(() => page.evaluate(() => !window.speechSynthesis.now), 90000, 300), "the sleep timer stops the voice");
  await sleep(500);
  const count = (await said()).join(" ").split(" ").length;
  check(Math.abs(count - second) < 40, "at the end of the chapter", `${count} words of ${second}`);
  await v.close();

  // A text in another language gets a voice of that language.
  v = await open(browser);
  page = v.page;
  await show(page, ITALIAN);
  await button(page, "Listen").click();
  const it = await until(async () => page.evaluate(() => window.qaSaid()[0]), 4000);
  // (no voice chosen: the browser takes its own for that language)
  check(it?.lang.startsWith("it") && (it.voice ?? "qa-it") === "qa-it", "an Italian text is read as Italian", it);
  await v.close();
});

await part("panels", async () => {
  await fresh(PAPER);
  const v = await open(browser);
  const { page } = v;
  await show(page, PAPER);

  await button(page, "Contents").click();
  const side = page.getByRole("complementary", { name: "Contents" });
  await side.waitFor();
  check((await side.getByRole("tab", { selected: true }).count()) === 1 && (await page.evaluate(() => Boolean(document.activeElement?.closest("aside")))), "Contents opens beside the page and takes the focus");
  await side.getByRole("tab", { name: "Chapters" }).click();
  await turning(page, () => side.getByRole("button", { name: /^3 Chapter/ }).click());
  check((await pageNumber(page)) === 7, "a chapter leads to its page", await where(page));
  check(await until(() => button(page, /^Back to page/).count(), 2000), "with the way back");
  await turning(page, () => side.getByRole("button", { name: /^1 Chapter/ }).click());
  check(await until(async () => (await button(page, /^Back to page/).count()) === 0, 2000), "which goes when one is back by oneself");
  await turning(page, () => side.getByRole("button", { name: /^3 Chapter/ }).click());
  await page.keyboard.press("Escape");
  check(!(await side.count()) && (await page.evaluate(() => document.activeElement?.getAttribute("aria-label"))) === "Contents", "Escape closes it, and the focus is back on its button");

  await page.keyboard.press("/");
  const search = page.getByRole("complementary", { name: "Search in this document" });
  await search.getByRole("textbox").fill("zephyr1");
  check(await until(() => search.getByText(/^\d+ places?$|^1 place$/).count(), 5000), "search finds words while typing");
  await turning(page, () => search.getByRole("listitem").first().getByRole("button").click());
  check((await words(page)).some((w) => w.startsWith("zephyr1")), "and leads to them");
  check(await until(() => button(page, /^Back to page/).count(), 2000), "with the way back");
  await search.getByRole("textbox").fill("nowhere to be found");
  check(await until(() => search.getByText(/^Nothing found/).count(), 4000), "and says when there is nothing");
  await page.keyboard.press("Escape");

  await button(page, "More").click();
  const menu = page.getByRole("dialog", { name: "More" });
  await menu.getByRole("button", { name: "Go to page…" }).click();
  await page.getByLabel("Page", { exact: true }).fill("99");
  await button(page, "Go").click();
  check((await page.getByRole("alert").filter({ hasText: "pages 1–12" }).count()) > 0, "a page that isn't there is explained");
  await page.getByLabel("Page", { exact: true }).fill("5");
  await turning(page, () => page.keyboard.press("Enter"));
  check((await pageNumber(page)) === 5, "Go to page goes there", await where(page));

  await button(page, "More").click();
  await menu.getByRole("button", { name: "Catch me up" }).click();
  const recap = page.getByRole("complementary", { name: "Catch me up" });
  check(await until(() => recap.getByText("Only from what comes before this page.").count(), 15000), "Catch me up gives a recap", (await recap.innerText().catch(() => "")).slice(0, 160));

  await button(page, "More").click();
  await menu.getByRole("button", { name: "Original pages" }).click();
  const picture = page.getByRole("img", { name: "Page 5 of 12" });
  check(await until(() => picture.evaluate((x) => x.naturalWidth > 0).catch(() => false), 15000), "Original pages shows the page one is on");
  check((await page.locator('img[alt^="Page "]').count()) <= 3, "and only its neighbours are loaded");
  await sleep(1800);
  const read = (await progress(PAPER))?.lastWordIndex;
  await button(page, "Next page").click();
  await page.keyboard.press("ArrowRight");
  check(await until(() => page.getByText("Page 7 of 12").count(), 3000), "they turn with the button and the keys");
  await button(page, "Larger").click();
  await sleep(1700);
  check((await progress(PAPER))?.lastWordIndex === read, "looking at them doesn't move the reading place");
  await button(page, "Read from page 7").click();
  check(await until(async () => (await pageNumber(page).catch(() => 0)) === 7, 4000), "Read from page 7 goes on there", await where(page).catch(String));

  await button(page, "More").click();
  await menu.getByRole("button", { name: /^About/ }).click();
  check(await until(() => page.getByText("Opens: it is saved on this device").count(), 8000), "About says that it is saved on this device");
  await page.keyboard.press("Escape");
  noErrors(v, "panels");
  await v.close();
});

await part("display", async () => {
  await fresh(PAPER);
  const v = await open(browser);
  const { page } = v;
  await show(page, PAPER);
  const style = async () => (await chapter(page)).frame.evaluate(() => {
    const s = getComputedStyle(document.body);
    return { size: parseFloat(s.fontSize), font: s.fontFamily, line: parseFloat(s.lineHeight) / parseFloat(s.fontSize), page: getComputedStyle(document.documentElement).backgroundColor, columns: Number(s.columnCount) || 0, scrolls: document.documentElement.scrollHeight > innerHeight + 200 };
  });
  const was = await style();
  await page.keyboard.press("d");
  const panel = page.getByRole("complementary", { name: "Display options" });
  await panel.getByRole("button", { name: "Text size: more" }).click();
  await panel.getByRole("button", { name: "Text size: more" }).click();
  check(await until(async () => (await style()).size > was.size, 3000), "the text grows");
  await panel.getByRole("button", { name: "OpenDyslexic" }).click();
  check(await until(async () => /dyslexic/i.test((await style()).font), 3000), "the font changes", (await style()).font);
  await panel.getByRole("button", { name: "Line spacing: more" }).click();
  check(await until(async () => (await style()).line > was.line, 3000), "the lines move apart");
  await panel.getByRole("button", { name: "One page" }).click();
  check(await until(async () => (await style()).columns <= 1, 3000), "one page instead of two", (await style()).columns);
  await panel.getByRole("button", { name: "Scroll", exact: true }).click();
  check(await until(async () => (await style()).scrolls, 3000), "or scrolling");
  await panel.getByRole("tab", { name: "Light" }).click();
  await panel.getByRole("button", { name: /Sepia/ }).click();
  check(await until(async () => (await style()).page !== was.page, 3000), "the page's colour changes", (await style()).page);
  await page.reload();
  const now = await until(async () => {
    const s = await style().catch(() => null);
    return s && s.scrolls && /dyslexic/i.test(s.font) ? s : null;
  }, 6000);
  check(Boolean(now) && now.size > was.size && now.page !== was.page, "all of it stays after a reload");
  await page.keyboard.press("d");
  await panel.getByRole("button", { name: "Reset" }).click();
  check(await until(async () => (await style()).size === was.size && (await style()).page === was.page, 3000), "Reset brings the usual look back");
  noErrors(v, "display");
  await v.close();
});

await part("phone", async () => {
  await fresh(PAPER);
  const v = await open(browser, { size: "phone" });
  const { page } = v;
  await show(page, PAPER);
  check((await button(page, "Display options").count()) === 0, "reading: nothing but the page, one line and Listen");
  await page.touchscreen.tap(195, 380);
  check(await until(() => button(page, "Display options").count(), 3000), "a tap in the middle brings the controls");
  check((await page.getByRole("slider", { name: "Place in the document" }).count()) === 1, "with the slider over the whole document");
  await button(page, "Contents").click();
  const sheet = page.getByRole("dialog", { name: "Contents" });
  await sheet.waitFor();
  await sheet.getByRole("tab", { name: "Chapters" }).click();
  await turning(page, () => sheet.getByRole("button", { name: /^2 Chapter/ }).click());
  check(!(await sheet.count()), "choosing a chapter closes the list");
  await page.touchscreen.tap(195, 380);
  await until(async () => !(await button(page, "Display options").count()), 3000);
  check(!(await button(page, "Display options").count()), "a tap on the page puts them away again");
  await sleep(500); // (the tap's own click may still come: the page doesn't take it for another)
  check(Boolean(await turning(page, () => page.touchscreen.tap(375, 420))), "a tap at the right edge turns the page");
  check(Boolean(await turning(page, () => page.touchscreen.tap(14, 420))), "and at the left edge back");

  // Listening: one tap still calls the controls, two on a word send the voice there.
  const controls = () => button(page, "Display options").count();
  const away = async () => {
    if (await controls()) await page.touchscreen.tap(195, 380);
    await until(async () => !(await controls()), 3000);
    await sleep(500);
  };
  const said = () => page.evaluate(() => window.qaSaid().map((x) => x.text));
  await button(page, "Listen").first().click();
  await until(async () => (await said()).length > 0, 4000);
  await away();
  /** Some words well inside the page: at its sides a tap turns it. */
  const inside = async () => {
    for (let from = 25; from < 80; from++) {
      const text = await phrase(page, from, 3);
      const b = text && (await boxOf(page, text));
      if (b && b.x1 > 100 && b.x1 < 270) return { text, x: b.x1 + 6, y: b.y1 };
    }
    throw new Error("no words in the middle of the page");
  };
  let to = await inside();
  await page.touchscreen.tap(to.x, to.y);
  check(await until(controls, 3000), "while listening, too, one tap brings the controls");
  check(!(await said()).some((t) => t.startsWith(to.text)), "and the voice stays where it is");
  await away();
  to = await inside();
  await page.touchscreen.tap(to.x, to.y);
  await page.touchscreen.tap(to.x, to.y);
  check(await until(async () => (await said()).some((t) => t.startsWith(to.text)), 4000), "two taps on a word send the voice there", `“${to.text}”, said: ${(await said()).at(-1).slice(0, 40)}`);
  check(!(await controls()), "without the controls");
  noErrors(v, "phone");
  await v.close();
});

await part("states", async () => {
  const v = await open(browser);
  const { page, context } = v;
  await page.goto(`${WEB}/app/read/?doc=0123456789abcdef01234567`);
  check(await until(() => page.getByRole("heading", { name: /isn’t in your library/ }).count(), 8000), "a document that is gone says so");
  check((await page.getByRole("link", { name: "Back to the library" }).count()) > 0, "and leads back to the library");
  await page.goto(`${WEB}/app/read/?doc=${id("scan_0042")}`);
  check(await until(() => button(page, "Try again").count(), 8000), "a failed document says so and offers to try again");
  await page.goto(`${WEB}/app/read/?doc=${id("Hong–Ou")}`);
  check(await until(() => page.getByText(/^Preparing/).count(), 8000), "one that is being prepared says how far it is");
  await context.route(`**/documents/${PLAIN}**`, (r) => r.abort());
  await page.goto(`${WEB}/app/read/?doc=${PLAIN}`);
  check(await until(() => page.getByRole("heading", { name: /isn’t on this device yet/ }).count(), 15000), "without the server: what to do");
  await context.unroute(`**/documents/${PLAIN}**`);
  await button(page, "Try again").click();
  check(Boolean(await chapter(page).catch(() => null)), "and Try again opens it");
  check((await button(page, "Contents").count()) === 1 && /of 40/.test(await where(page)), "a text without chapters has its pages", await where(page));
  await v.close();
});

await part("offline", async () => {
  if (BROWSER === "firefox") return section("  (Playwright's Firefox has no service workers)");
  await fresh(PAPER);
  const v = await open(browser, { worker: true });
  const { page, context } = v;
  await show(page, PAPER);
  const ready = await until(() => page.evaluate(async () => (await navigator.serviceWorker.getRegistration())?.active?.state === "activated" && Boolean(navigator.serviceWorker.controller)).catch(() => false), 20000, 250);
  check(ready, "the app is kept for opening without a connection");
  const kept = (doc) => page.evaluate((id) => new Promise((ok) => {
    const o = indexedDB.open("np-offline");
    o.onsuccess = () => {
      const g = o.result.transaction("documents").objectStore("documents").get(id);
      g.onsuccess = () => ok(Boolean(g.result?.complete));
      g.onerror = () => ok(false);
    };
    o.onerror = () => ok(false);
  }), doc);
  check(await until(() => kept(PAPER), 15000, 250), "and so is the document");
  await show(page, EPUB);
  check(await until(() => kept(EPUB), 20000, 250), "and a whole book, in the background");
  await context.setOffline(true);
  await page.goto(`${WEB}/app/read/?doc=${PAPER}`).catch(() => undefined);
  check(Boolean(await chapter(page).catch(() => null)) && (await words(page)).length > 50, "without a connection the document opens");
  await turning(page, () => page.keyboard.press("ArrowRight"));
  const some = await phrase(page, 10);
  await select(page, some);
  await page.getByRole("toolbar", { name: "Selected words" }).getByRole("button", { name: "Blue" }).click();
  const mark = await pageMark(page);
  await sleep(400);
  await page.reload().catch(() => undefined);
  check(await until(async () => (await pageMark(page).catch(() => "")) === mark, 8000), "the place is kept");
  check(await until(async () => (await painted(page)).includes("blue"), 4000), "and the highlight");
  await page.goto(`${WEB}/app/read/?doc=${EPUB}`).catch(() => undefined);
  check(Boolean(await chapter(page).catch(() => null)), "so does the EPUB");
  await page.keyboard.press("t");
  await page.getByRole("button", { name: /^1\. The first light/ }).click();
  check(await until(() => pictureShown(page), 8000), "with its pictures");
  await page.goto(`${WEB}/app/library/`).catch(() => undefined);
  check(await until(() => page.getByText("Twelve pages on two detectors").count(), 8000), "and the library");
  await context.setOffline(false);
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  check(await until(async () => (await marksOf(PAPER)).some((a) => a.color === "blue"), 20000), "with a connection again, what was marked is sent");
  await v.close();

  // Not signed in to stay: nothing is left behind.
  const w = await open(browser, { kept: false });
  await show(w.page, PAPER);
  await sleep(1500);
  const left = await w.page.evaluate(async () => (await indexedDB.databases?.())?.some((d) => d.name === "np-offline") ?? false);
  check(!left, "without “Keep me signed in” no document is stored");
  await w.close();
});

await part("waiting", async () => {
  // Read here while the server can't say what was read elsewhere.
  await fresh(PAPER);
  await api(`/documents/${PAPER}/progress`, { token, method: "PATCH", json: { progress: 0.61, lastWordIndex: 3000, lastPage: 8, at: new Date().toISOString() } });
  const v = await open(browser);
  const { page } = v;
  const away = (r) => (r.request().method() === "GET" ? r.fulfill({ status: 503, headers: { "access-control-allow-origin": "*" }, body: "{}" }) : r.continue());
  await page.route(`**/documents/${PAPER}/progress`, away);
  await show(page, PAPER);
  await turning(page, () => page.keyboard.press("ArrowRight"));
  await sleep(500);
  await page.goto(`${WEB}/app/library/`);
  await page.unroute(`**/documents/${PAPER}/progress`);
  await page.reload();
  await sleep(4000);
  check((await progress(PAPER))?.lastWordIndex === 3000, "a page turned without knowing doesn't write over the place reached elsewhere");
  await show(page, PAPER);
  const offer = button(page, /^Back to page/);
  check(await until(() => offer.count(), 5000), "and once it is open again both places are there");
  await turning(page, () => offer.click());
  check((await pageNumber(page)) >= 7, "a tap leads to the other one", await where(page));

  // A document that is gone doesn't hold up what waits for others.
  await page.goto(`${WEB}/app/library/`);
  await page.evaluate(
    ({ id }) =>
      new Promise((ok) => {
        const o = indexedDB.open("np-offline");
        o.onsuccess = () => {
          const tx = o.result.transaction("places", "readwrite");
          tx.objectStore("places").put({ id, kind: "text", position: 5, at: new Date().toISOString(), unsent: true, heard: null, body: { progress: 0.1, lastWordIndex: 5, lastPage: 1 } });
          tx.oncomplete = () => (o.result.close(), ok());
        };
      }),
    { id: "0123456789abcdef01234567" },
  );
  const asked = [];
  page.on("request", (r) => r.method() === "GET" && /0123456789abcdef01234567/.test(r.url()) && asked.push(r.url()));
  for (let i = 0; i < 2; i += 1) {
    await page.reload();
    await sleep(3000);
  }
  check(asked.length === 1, "the place of a deleted document is asked for once and then forgotten", asked.length);

  // A note is kept while it is typed, whichever way the page goes.
  for (const how of ["Back to the library", "reload", "the tab closes"]) {
    await fresh(PAPER);
    const w = await open(browser, { kept: false });
    await show(w.page, PAPER);
    await select(w.page, await phrase(w.page, 30));
    await w.page.getByRole("toolbar", { name: "Selected words" }).getByRole("button", { name: "Note", exact: true }).click();
    await w.page.getByLabel("Your note").pressSequentially(`half a thought, ${how}`, { delay: 5 });
    if (how === "reload") await w.page.reload();
    else if (how === "the tab closes") await w.page.close({ runBeforeUnload: false });
    else await w.page.goto(`${WEB}/app/library/`);
    check(await until(async () => (await marksOf(PAPER)).some((a) => a.note === `half a thought, ${how}`), 6000), `a note that is being typed survives: ${how}`);
    await w.close();
  }
  // Signed in for the tab only, and the server away: a highlight waits in the tab.
  await fresh(PAPER);
  const t = await open(browser, { kept: false });
  await show(t.page, PAPER);
  await sleep(800);
  await t.page.route(`${API}/**`, (r) => r.abort());
  await select(t.page, await phrase(t.page, 30));
  await t.page.getByRole("toolbar", { name: "Selected words" }).getByRole("button", { name: "Blue" }).click();
  await sleep(300);
  await t.page.getByRole("link", { name: "Back to the library" }).first().click();
  await t.page.getByRole("heading", { level: 1, name: "Library" }).waitFor();
  await t.page.unroute(`${API}/**`);
  await t.page.reload();
  check(await until(async () => (await marksOf(PAPER)).some((a) => a.color === "blue"), 8000), "what a tab couldn't send waits in it");
  check(await until(() => t.page.evaluate(() => sessionStorage.getItem("np.app.waiting.v1") === null), 3000), "and only until it is sent");
  await t.close();
  noErrors(v, "waiting");
  await v.close();
});

await part("fit", async () => {
  await fresh(PAPER);
  const panels = [
    ["contents", (p) => p.keyboard.press("t")],
    ["search", (p) => p.keyboard.press("/")],
    ["display options", (p) => p.keyboard.press("d")],
    ["study", (p) => p.keyboard.press("s")],
  ];
  for (const [size, look] of [["phone", "signal"], ["phone", "classic-light"], ["desktop", "classic"], ["desktop", "signal-light"]]) {
    const v = await open(browser, { size, look });
    const { page } = v;
    await show(page, PAPER);
    await axe(page, `${size}, ${look}: reading`);
    if (size === "phone") {
      await page.touchscreen.tap(195, 380);
      await button(page, "Display options").waitFor();
      await axe(page, `${size}, ${look}: with the controls`);
    }
    for (const [name, act] of panels) {
      await act(page);
      await sleep(350);
      await axe(page, `${size}, ${look}: ${name}`);
      await page.keyboard.press("Escape");
      await sleep(120);
    }
    await button(page, "Listen").click();
    await sleep(250);
    await axe(page, `${size}, ${look}: reading aloud`);
    await v.close();
  }
  for (const [name, viewport, big] of [["200 % text on a phone", { width: 390, height: 844 }, true], ["320 × 256", { width: 320, height: 256 }], ["a phone lying down", { width: 844, height: 390 }], ["200 % text on a desktop", { width: 1280, height: 800 }, true]]) {
    const v = await open(browser, { size: "phone", context: { viewport, hasTouch: true, isMobile: false } });
    const { page } = v;
    if (big) await v.context.addInitScript(() => window.top === window && document.addEventListener("DOMContentLoaded", () => (document.documentElement.style.fontSize = "200%")));
    await show(page, PAPER);
    check((await words(page)).length > 10, `${name}: there are words on the page`, (await words(page)).length);
    await page.keyboard.press("Enter");
    await sleep(300);
    await fits(page, name);
    const cut = await page.evaluate(() => [...document.querySelectorAll("button, a[href], input")].filter((x) => x.checkVisibility?.({ visibilityProperty: true, opacityProperty: true }) !== false && !x.closest("[inert]")).filter((x) => { const b = x.getBoundingClientRect(); return b.width > 2 && (b.right > innerWidth + 1 || b.left < -1 || b.bottom > innerHeight + 1 || b.top < -1); }).map((x) => x.getAttribute("aria-label") || x.textContent.slice(0, 30)));
    check(cut.length === 0, `${name}: every control is on the screen`, cut.join(", "));
    await page.keyboard.press("d");
    await sleep(300);
    await fits(page, `${name}, display options`);
    await page.screenshot({ path: `${OUT}/fit-${viewport.width}x${viewport.height}${big ? "-200" : ""}.png` });
    await v.close();
  }
});

await part("speed", async () => {
  if (!CHROMIUM) return section("  (measured in Chromium)");
  await fresh(PAPER);
  await fresh(BOOK);
  // When the first page is there: the moment its frame is no longer hidden.
  const watch = () => {
    if (window.top !== window) return;
    window.qaLong = [];
    new PerformanceObserver((l) => window.qaLong.push(...l.getEntries().map((e) => [Math.round(e.startTime), Math.round(e.duration)]))).observe({ type: "longtask", buffered: true });
    new MutationObserver(() => {
      if (!window.qaFirst && document.querySelector('iframe.np-frame:not([aria-hidden="true"])')) window.qaFirst = performance.now();
    }).observe(document, { subtree: true, childList: true, attributes: true, attributeFilter: ["aria-hidden"] });
  };
  const time = async (doc, slow) => {
    const v = await open(browser, { size: "phone" });
    await v.context.addInitScript(watch);
    if (slow) await (await v.context.newCDPSession(v.page)).send("Emulation.setCPUThrottlingRate", { rate: slow });
    await v.page.goto(`${WEB}/app/read/?doc=${doc}`);
    const ms = await until(() => v.page.evaluate(() => window.qaFirst), 20000, 30);
    return { v, ms: Math.round(ms) };
  };
  const paper = await time(PAPER);
  check(paper.ms < 1000, `a 12-page paper: ${paper.ms} ms to its first page (at most 1000)`, paper.ms);
  await paper.v.close();
  const book = await time(BOOK, 4);
  check(book.ms < 2500, `a 700-page text on a slow phone (4 × slower): ${book.ms} ms (at most 2500)`, book.ms);
  await book.v.close();

  const quick = await time(BOOK);
  const { page } = quick.v;
  await sleep(1500);
  const from = await page.evaluate(() => performance.now());
  for (let i = 0; i < 40; i++) await turning(page, () => page.keyboard.press("ArrowRight"), 3000);
  const longest = await page.evaluate((from) => Math.max(0, ...window.qaLong.filter(([at]) => at > from).map(([, ms]) => ms)), from);
  check(longest <= 50, `40 page turns: the longest wait is ${longest || "under 50"} ms (at most 50)`, longest);
  await quick.v.close();
});

await browser.close();
finish();
