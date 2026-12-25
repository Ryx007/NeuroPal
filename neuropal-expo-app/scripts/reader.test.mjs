// The reader's session (src/reader/session.js) with everything around it: the
// real store, files, HTTP layer, voice engine and shared rules, against a small
// server like neuropal-backend's document routes, a stand-in for the reading
// page (40 words a screen) and one for the phone's voice.
import assert from "node:assert/strict";
import { beforeEach, mock, test } from "node:test";

import { connectServer, disk, server, settle } from "./stubs.mjs";

// ---- the phone's voice: `say(n)` speaks n words, piece after piece ------------
const voice = { queue: [], said: [], stops: 0, list: [] };
const speech = {
  speak(text, options) {
    const piece = { text, options, words: [...text.matchAll(/\S+/g)], at: -1 };
    voice.queue.push(piece);
    voice.said.push(piece);
  },
  async stop() {
    voice.stops += 1;
    const gone = voice.queue.splice(0);
    for (const p of gone) p.options.onStopped?.();
  },
  getAvailableVoicesAsync: async () => voice.list,
};
const others = globalThis.require;
globalThis.require = (id) => (id === "expo-speech" ? speech : /reader-core\/assets\/font/.test(id) ? { FONT_CSS: "" } : others(id));
async function say(n) {
  await settle(2);
  for (let i = 0; i < n; i += 1) {
    const p = voice.queue[0];
    if (!p) return i;
    if (p.at < 0) p.options.onStart();
    p.at += 1;
    p.options.onBoundary({ charIndex: p.words[p.at].index });
    if (p.at === p.words.length - 1) {
      voice.queue.shift();
      p.options.onDone();
      await settle(3);
    }
  }
  return n;
}

const link = await import("../src/store/ApiLink.js");
const net = await import("../src/services/network.js");
await connectServer(net.apiClient);
const { AppState } = await import("react-native");
const { appStore } = await import("../src/store/index.js");
const { phone } = await import("../src/store/phone.js");
const { resolveSignalPalette } = await import("../src/theme/tokens/index.js");
const { packPosition } = await import("../src/reader-core/index.js");
const { chapterTokens } = await import("../src/reader-core/epub-words.js");
const A = await import("../src/store/slices/authSlice.js");
const L = await import("../src/store/slices/librarySlice.js");
const U = await import("../src/store/slices/uiSlice.js");
const S = await import("../src/reader/session.js");
const O = await import("../src/reader/offline.js");
const { sendUnsent, startReading } = await import("../src/reader/start.js");
const { keepNow } = await import("../src/reader/keep.js");
const Study = await import("../src/reader/study.js");
const { shown } = await import("../src/components/toast");
await link.apiReady;
await settle();
await phone.load();
await phone.use("ryx");
startReading();
const palette = resolveSignalPalette({});

// ---- the server ------------------------------------------------------------------
const sentence = (k, n) => `${Array.from({ length: n - 1 }, (_, i) => `w${k}x${i}`).join(" ")} end.`;
const textOf = (paragraphs) => Array.from({ length: paragraphs }, (_, k) => sentence(k, 10)).join("\n\n");
const xhtml = (words) => `<html><head><title>x</title></head><body>${words}</body></html>`;
const chapter = (name, sentences) => xhtml(`<h1>${name}</h1>${Array.from({ length: sentences }, (_, k) => `<p>${sentence(`${name}${k}`, 10)}</p>`).join("")}`);

const db = {};
beforeEach(async () => {
  S.openNow()?.stop();
  await settle();
  mock.timers.reset();
  voice.queue.length = 0;
  voice.said.length = 0;
  shown.length = 0;
  disk.clear();
  AppState.emit("active");
  Object.assign(db, {
    offline: false,
    fail: {}, // "GET progress" → how many times 502
    place: {},
    marks: {},
    chapters: { "OPS/c1.xhtml": chapter("one", 12), "OPS/c2.xhtml": xhtml('<img src="plate.png" alt=""/>'), "OPS/c3.xhtml": chapter("three", 12), "OPS/c4.xhtml": chapter("four", 6) },
    docs: {
      text: { _id: "text", title: "A paper", type: "txt", status: "ready", ingestFinishedAt: "2026-12-01T00:00:00.000Z", body: textOf(60) },
      book: { _id: "book", title: "A book", type: "epub", status: "ready", ingestFinishedAt: "2026-12-01T00:00:00.000Z" },
    },
  });
  server.requests.length = 0;
  server.handler = async (r) => {
    if (db.offline) return "offline";
    const [, id, what = "", ...rest] = r.url.split("/");
    const name = `${r.method} ${what || "document"}`;
    if (db.fail[name] > 0) {
      db.fail[name] -= 1;
      return { status: 502, data: { error: "Bad gateway" } };
    }
    const doc = db.docs[id];
    if (!doc) return { status: 404, data: { error: "document not found" } };
    if (what === "") return { data: { ...doc, body: undefined } };
    if (what === "text") return { data: { text: doc.body, title: doc.title, toc: [], pageMap: [], pageCount: 0 } };
    if (what === "ticket") return { data: { ticket: "pass", expiresAt: "2099-01-01T00:00:00.000Z" } };
    if (what === "epub-manifest") {
      const spine = Object.entries(db.chapters).map(([href, x], i) => ({ href, title: `Chapter ${i + 1}`, words: chapterTokens(x).words.length }));
      return { data: { spine, toc: spine.map((s, i) => ({ title: s.title, href: s.href, chapter: i, word: 0, children: [] })), pageList: [], meta: { title: doc.title, authors: ["N. N."], language: "it" } } };
    }
    if (what === "epub") return { data: db.chapters[rest.join("/")] };
    if (what === "annotations") {
      const all = (db.marks[id] ??= []);
      for (const a of r.body.items) {
        const k = all.findIndex((x) => x.id === a.id);
        if (k < 0) all.push(a);
        else if (a.updatedAt >= all[k].updatedAt) all[k] = a;
      }
      return { data: { items: structuredClone(all), now: new Date().toISOString() } };
    }
    if (what === "progress") {
      const was = db.place[id];
      if (r.method === "PATCH" && r.body.at && (!was || r.body.at >= was.positionAt)) db.place[id] = { ...was, ...r.body, positionAt: r.body.at, lastOpenedAt: r.body.at };
      return { data: structuredClone(db.place[id] ?? { progress: null, lastWordIndex: null, lastPage: null, positionAt: null, lastOpenedAt: null }) };
    }
    if (what === "query" || what === "summarize") return { data: { answer: "Because.", citations: [{ page: 3, excerpt: "w0x0 w0x1", chunkId: "x" }] } };
    return { status: 500, data: {} };
  };
  appStore.dispatch(A.hydrateUser({ id: "ryx", email: "ryx@example.com" }));
  appStore.dispatch(L.hydrateLibrary({ docs: [] }));
  appStore.dispatch(U.setWpm(175));
  mock.timers.enable({ apis: ["setTimeout", "setInterval", "Date"], now: Date.parse("2026-12-25T10:00:00.000Z") });
});

const patches = (id) => server.requests.filter((r) => r.method === "PATCH" && r.url === `documents/${id}/progress`).map((r) => r.body);
const pass = async (ms) => {
  mock.timers.tick(ms);
  await settle();
};

// ---- the reading page, as far as the session can tell ------------------------------
const SCREEN = 40;
class Page {
  constructor(session) {
    this.s = session;
    this.got = [];
    this.words = new Map(); // chapter → how many
    this.current = null; // { chapter, first }
    session.setLook({ palette, skin: "signal", still: true, screenReader: false });
    session.attach((m) => this.receive(m));
  }
  of(type) {
    return this.got.filter((m) => m.type === type);
  }
  receive(m) {
    this.got.push(m);
    if (m.type === "open" || m.type === "go") {
      const at = m.type === "open" ? m.at : m;
      this.wants = { chapter: at.chapter, word: at.word ?? 0, reason: m.reason ?? (m.type === "open" ? "open" : "go") };
      this.show();
    }
    if (m.type === "chapter") {
      if (m.kind === "epub" && !this.words.has(m.index)) {
        this.words.set(m.index, 0);
        this.count(m);
      } else this.show();
      if (m.kind === "text") {
        const part = this.s.state.book.doc.parts[m.index];
        this.words.set(m.index, part.end - part.start);
        this.show();
      }
    }
    if (m.type === "speak" && m.follow && this.current && !this.shows(m.chapter, m.word)) {
      this.wants = { chapter: m.chapter, word: m.word, reason: "voice" };
      this.show();
    }
  }
  count(m) {
    const t = chapterTokens(m.xhtml);
    this.words.set(m.index, t.words.length);
    this.s.onPage({ type: "tokens", chapter: m.index, count: t.words.length, ...t });
    this.show();
  }
  shows(chapter, word) {
    return this.current.chapter === chapter && word >= this.current.first && word < this.current.first + SCREEN;
  }
  show() {
    const { wants } = this;
    if (!wants) return;
    if (!this.words.has(wants.chapter)) {
      this.s.onPage({ type: "need", chapter: wants.chapter });
      return;
    }
    this.wants = null;
    this.at(wants.chapter, Math.floor(wants.word / SCREEN) * SCREEN, wants.reason);
  }
  at(chapter, first, reason) {
    const n = this.words.get(chapter);
    this.current = { chapter, first };
    this.s.onPage({ type: "page", chapter, first, last: Math.max(first, Math.min(n, first + SCREEN) - 1), atStart: first === 0, atEnd: first + SCREEN >= n, reason });
  }
  /** A finger turns the page. */
  turn(dir = 1) {
    this.at(this.current.chapter, this.current.first + dir * SCREEN, "turn");
  }
}
async function openAs(id, wish) {
  const s = S.openDocument(id, wish);
  const page = new Page(s);
  await settle(20);
  return { s, page };
}

// ---- the place ---------------------------------------------------------------------

test("a place nobody could ask for is never written over (EXA-1)", async () => {
  db.place.text = { lastWordIndex: 400, progress: 0.66, positionAt: "2026-12-24T10:00:00.000Z", lastOpenedAt: "2026-12-24T10:00:00.000Z" };
  db.fail["GET progress"] = 2;
  const { s, page } = await openAs("text");
  assert.equal(s.state.phase, "open");
  s.leaving();
  await pass(1600);
  assert.deepEqual(patches("text"), [], "opening and leaving say nothing");
  await pass(2000); // asked again, refused again
  await pass(4000); // and again: now it answers
  assert.equal(s.state.position, 400);
  assert.equal(page.of("go").at(-1).word, 400);
  assert.deepEqual(patches("text"), []);
});

test("an answer that comes late doesn't take the page from under the reader", async () => {
  db.place.text = { lastWordIndex: 560, progress: 0.9, positionAt: "2026-12-24T10:00:00.000Z", lastOpenedAt: "2026-12-24T10:00:00.000Z" };
  db.fail["GET progress"] = 1;
  const { s, page } = await openAs("text");
  page.turn();
  page.turn();
  await pass(2100);
  assert.equal(s.state.position, 80, "where they are now stands");
  assert.equal(s.state.back, 560, "and the old place is a tap away");
  assert.equal(patches("text").at(-1).lastWordIndex, 80);
});

test("reading by eye is kept: the first word on the screen, here at once, on the server after a moment", async () => {
  const { page } = await openAs("text");
  page.turn();
  await settle();
  assert.equal(JSON.parse(disk.get("file:///data/files/np/places/text.json")).position, 40);
  assert.equal(patches("text").length, 0);
  await pass(1600);
  assert.deepEqual([patches("text").length, patches("text")[0].lastWordIndex], [1, 40]);
  assert.ok(patches("text")[0].at && patches("text")[0].progress > 0);
});

test("a phone that only lay there writes nothing over a newer place (EXA-2)", async () => {
  const { s, page } = await openAs("text");
  page.turn();
  await pass(1600);
  server.requests.length = 0;
  // Read on on the laptop, while the phone is locked and woken again.
  db.place.text = { ...db.place.text, lastWordIndex: 500, positionAt: "2026-12-25T11:00:00.000Z" };
  AppState.emit("background");
  await pass(1600);
  assert.deepEqual(patches("text").filter((b) => b.at), []);
  AppState.emit("active");
  await settle();
  assert.equal(s.state.position, 500);
  assert.equal(s.state.back, 40, "the way back");
  assert.equal(page.of("go").at(-1).word, 500);
  s.goBack();
  await settle();
  assert.deepEqual([s.state.position, s.state.back], [40, null]);
});

test("a place read without a connection is sent by the next start, and once", async () => {
  const first = await openAs("text");
  db.offline = true;
  first.page.turn();
  await pass(1600);
  first.s.stop();
  await settle();
  assert.equal(JSON.parse(disk.get("file:///data/files/np/places/text.json")).unsent, true);
  db.offline = false;
  server.requests.length = 0;
  await sendUnsent();
  await sendUnsent();
  assert.deepEqual(patches("text").map((b) => b.lastWordIndex), [40]);
});

test("read on elsewhere while this phone was offline: nothing is wiped out unseen", async () => {
  const first = await openAs("text");
  db.offline = true;
  first.page.turn();
  await pass(1600);
  first.s.stop();
  await settle();
  // Meanwhile the laptop got to word 500.
  db.place.text = { ...db.place.text, lastWordIndex: 500, lastPage: 1, progress: 0.8, positionAt: "2026-12-24T10:00:00.000Z", lastOpenedAt: "2026-12-24T10:00:00.000Z" };
  db.offline = false;
  server.requests.length = 0;
  await sendUnsent();
  assert.deepEqual(patches("text"), [], "the document isn't open: it waits");
  const { s } = await openAs("text");
  await pass(1600);
  assert.deepEqual([s.state.position, s.state.back], [40, 500], "this phone's place, and the other one a tap away");
  s.goBack();
  await pass(1600);
  assert.equal(patches("text").at(-1).lastWordIndex, 500);
  s.stop();
});

test("the connection comes back while reading: the server is asked before anything is written over", async () => {
  const { s, page } = await openAs("text");
  page.turn();
  await pass(1600);
  db.offline = true;
  page.turn();
  await pass(1600);
  const { at } = JSON.parse(disk.get("file:///data/files/np/places/text.json"));
  db.place.text = { ...db.place.text, lastWordIndex: 560, positionAt: new Date(Date.parse(at) - 1).toISOString() };
  db.offline = false;
  await pass(20000);
  assert.deepEqual([s.state.position, s.state.back], [80, 560]);
  s.stop();
});

test("the last word is the end: progress 1 (EXA-32)", async () => {
  const { s, page } = await openAs("text");
  page.at(0, 560, "turn");
  await pass(1600);
  assert.equal(patches("text").at(-1).progress, 1);
  s.stop();
  assert.equal(S.openNow(), null);
});

test("an EPUB's place is a chapter and a word in it", async () => {
  db.place.book = { lastWordIndex: 45, lastPage: 2, progress: 0.5, positionAt: "2026-12-24T10:00:00.000Z" };
  const { s, page } = await openAs("book");
  assert.deepEqual(page.of("open")[0], { type: "open", chapters: 4, at: { chapter: 2, word: 45 } });
  assert.equal(s.state.position, packPosition(2, 45));
  page.turn();
  await pass(1600);
  assert.deepEqual([patches("book")[0].lastPage, patches("book")[0].lastWordIndex], [2, 80]);
});

// ---- opening --------------------------------------------------------------------------

test("a saved document opens without a server, at its place", async () => {
  const { s, page } = await openAs("text");
  page.turn();
  await pass(1600); // the place, and the copy
  await settle();
  s.stop();
  await settle();
  db.offline = true;
  const again = await openAs("text");
  assert.deepEqual([again.s.state.phase, again.s.state.offline, again.s.state.position], ["open", true, 40]);
});

test("a book is saved chapter by chapter, and opens from there", async () => {
  const { s } = await openAs("book");
  await pass(1600);
  for (let i = 0; i < 12; i += 1) await pass(100);
  const record = JSON.parse(disk.get("file:///data/files/np/documents/book.json"));
  assert.deepEqual([record.complete, Object.keys(record.files).filter((f) => f.endsWith("xhtml")).length], [true, 4]);
  s.stop();
  await settle();
  db.offline = true;
  const { s: again, page } = await openAs("book");
  assert.equal(again.state.phase, "open");
  assert.match(page.of("chapter")[0].xhtml, /onexhtml|one0x0/);
});

test("without a copy and without a connection it says so, and opens when there is one", async () => {
  db.offline = true;
  const { s } = await openAs("text");
  assert.equal(s.state.problem.kind, "offline");
  db.offline = false;
  s.retry();
  await settle(20);
  assert.equal(s.state.phase, "open");
});

test("an edited note shows its new text (EXA-17)", async () => {
  const { s } = await openAs("text");
  await pass(1600);
  s.stop();
  await settle();
  db.docs.text = { ...db.docs.text, body: "Entirely new words here.", ingestFinishedAt: "2026-12-25T09:00:00.000Z" };
  const again = await openAs("text");
  assert.equal(again.s.state.book.excerpt(0, 3), "Entirely new words here.");
});

test("one chapter that couldn't be loaded doesn't lock the book (EXA-13)", async () => {
  db.fail["GET epub"] = 1;
  const { page } = await openAs("book");
  const [error] = page.of("chapterError");
  assert.equal(error.index, 0);
  page.s.onPage({ type: "retry", chapter: 0 });
  await settle(20);
  assert.equal(page.of("chapter")[0].index, 0);
});

// ---- the voice ----------------------------------------------------------------------------

test("words a minute is what is spoken: the rate starts from a voice's usual pace and learns its own (EXA-10)", async () => {
  appStore.dispatch(U.setWpm(350));
  const { s } = await openAs("text");
  s.listen();
  await settle();
  assert.equal(voice.said[0].options.rate, 2, "twice the usual 175");
  assert.equal(voice.said[0].options.language, "en");
  // This voice needs only half the time.
  for (let i = 0; i < 12; i += 1) {
    await say(10);
    mock.timers.tick(10 * (60000 / 700));
  }
  assert.ok(voice.said.at(-1).options.rate < 1.5, `rate ${voice.said.at(-1).options.rate}`);
});

test("the voice carries the place and the page, and there is no gap between two sentences", async () => {
  const { s, page } = await openAs("text");
  s.listen();
  await settle();
  assert.equal(voice.queue.length, 2, "the next sentence waits in the phone");
  await say(45);
  assert.equal(s.state.voiceAt, 44);
  assert.equal(page.current.first, 40, "the page turned with it");
  assert.deepEqual(page.of("speak").at(-1).sentence, [40, 49]);
  await pass(1600);
  assert.equal(patches("text").at(-1).lastWordIndex, 44);
});

test("into the next chapter, over one without words, to the end of the book (EXA-14)", async () => {
  const { s, page } = await openAs("book");
  s.listen();
  await settle();
  assert.equal(voice.said[0].options.language, "it", "the book's language");
  await say(121);
  await settle(10);
  assert.equal(s.state.voiceAt, packPosition(2, 0), "chapter 2 is a picture");
  assert.equal(s.state.voice.playing, true);
  assert.equal(page.current.chapter, 2);
  await say(121 + 61);
  await settle(10);
  assert.deepEqual([s.state.finished, s.state.voice.on], [true, false]);
  await pass(1600);
  assert.equal(patches("book").at(-1).progress, 1);
});

test("forward at the end of a paper stays at the end (EXA-23)", async () => {
  const { s } = await openAs("text");
  s.listen(591);
  await say(2);
  s.sentence(1);
  await say(1);
  assert.ok(s.state.position >= 590, `${s.state.position}`);
});

test("with the screen off: no timer, no page, and it still reads on, saves and falls asleep (EXA-24)", async () => {
  const { s, page } = await openAs("book");
  s.listen();
  s.setSleep("time", 5);
  await settle();
  await say(3);
  AppState.emit("background");
  page.receive = () => assert.fail("the page is told nothing");
  // From here on Android runs no timers: only the clock goes on.
  const clock = Date.now();
  const later = (min) => {
    mock.timers.reset();
    mock.timers.enable({ apis: ["Date"], now: clock + min * 60000 });
  };
  later(1);
  server.requests.length = 0;
  await say(118);
  await settle(10);
  assert.equal(s.state.voiceAt, packPosition(2, 0), "the next chapter was counted without the page");
  later(2);
  await say(20);
  assert.ok(patches("book").some((b) => b.lastPage === 2), "the server heard of it");
  later(6);
  await say(30);
  assert.equal(s.state.voice.playing, false, "asleep");
  assert.equal((s.state.voiceAt - packPosition(2, 1)) % 10, 0, "at the end of a sentence");
  assert.equal(s.state.voice.sleep, null);
});

test("a voice stopped by somebody else is paused, and says so (EXA-35)", async () => {
  const { s } = await openAs("text");
  s.listen();
  await say(5);
  await speech.stop(); // the voice list in Settings says a line
  await settle();
  assert.equal(s.state.voice.playing, false);
  assert.equal(appStore.getState().reader.playing, false);
  s.resume();
  await settle();
  assert.ok(voice.said.at(-2).text.startsWith("w0x4"), "on from the word it was at");
});

test("a picked voice is only for its own language", async () => {
  appStore.dispatch(U.pickVoice({ lang: "en", id: "english-1" }));
  const { s } = await openAs("book");
  s.listen();
  await settle();
  assert.equal(voice.said[0].options.voice, undefined);
  s.stop();
  const paper = await openAs("text");
  paper.s.listen();
  await settle();
  assert.equal(voice.said.at(-1).options.voice, "english-1");
  appStore.dispatch(U.pickVoice({ lang: "en", id: null }));
});

test("turning away leaves the voice where it is, with a way back", async () => {
  const { s, page } = await openAs("text");
  s.listen();
  await say(5);
  page.at(0, 400, "turn");
  await settle();
  assert.equal(s.state.voice.away, true);
  await say(3);
  assert.equal(page.current.first, 400, "the page stays");
  assert.equal(s.state.position, 7, "the place is the voice's");
  s.backToVoice();
  await settle();
  assert.deepEqual([page.current.first, s.state.voice.away], [0, false]);
});

test("read on somewhere else in the app; closing the voice closes the document", async () => {
  const { s } = await openAs("text");
  s.listen();
  await say(3);
  s.setSeen(false);
  assert.equal(appStore.getState().reader.docId, "text");
  s.stopVoice();
  assert.equal(S.openNow(), null);
  assert.deepEqual([appStore.getState().reader.docId, appStore.getState().reader.playing], [null, false]);
});

// ---- bookmarks, highlights, notes ------------------------------------------------------------

const select = (s, start, end, text = "words") => s.onPage({ type: "select", chapter: 0, start, end, text, box: { left: 0, top: 0, right: 9, bottom: 9 }, done: true });

test("a highlight made without a connection is kept, sent later, and merged with the other device's", async () => {
  const first = await openAs("text");
  db.offline = true;
  select(first.s, 3, 5);
  first.s.highlight("green");
  await pass(1300);
  first.s.stop();
  await settle();
  const kept = JSON.parse(disk.get("file:///data/files/np/marks/text.json"));
  assert.deepEqual([kept.items.length, kept.dirty.length, kept.items[0].excerpt], [1, 1, "w0x3 w0x4 w0x5"]);
  db.offline = false;
  db.marks.text = [{ id: "laptop", kind: "highlight", wordStart: 20, wordEnd: 22, color: "pink", excerpt: "x", note: "", page: "1", createdAt: "2026-12-24T09:00:00.000Z", updatedAt: "2026-12-24T09:00:00.000Z", deletedAt: null }];
  const { s, page } = await openAs("text");
  assert.deepEqual(s.state.marks.map((a) => a.color), ["green", "pink"]);
  assert.deepEqual(db.marks.text.map((a) => a.color).sort(), ["green", "pink"]);
  assert.equal(page.of("marks").at(-1).items.length, 2);
});

test("deleting is a tombstone, and Undo puts the same one back", async () => {
  const { s } = await openAs("text");
  select(s, 3, 5);
  s.editNote();
  s.saveNote(s.state.selection.mark, "Why three?");
  await pass(1300);
  const { id } = s.state.marks[0];
  s.remove(id);
  await pass(1300);
  assert.equal(s.state.marks.length, 0);
  assert.ok(db.marks.text[0].deletedAt);
  shown.at(-1).action.onPress();
  await pass(1300);
  assert.deepEqual([s.state.marks[0].id, s.state.marks[0].note, db.marks.text[0].deletedAt], [id, "Why three?", null]);
});

test("after a note the next tap on the page brings the controls, not the end of a bar left over", async () => {
  const { s } = await openAs("text");
  select(s, 3, 5);
  s.editNote();
  s.close();
  assert.equal(s.state.selection, null);
  s.onPage({ type: "tap", chapter: 0, word: -1, x: 9, y: 9 });
  assert.equal(s.state.skim, true);
});

test("one tap calls the controls, also while listening; two on a word send the voice there", async () => {
  const { s } = await openAs("text");
  s.listen();
  await say(3);
  const tap = (word, more) => s.onPage({ type: "tap", chapter: 0, word, x: 9, y: 9, ...more });
  tap(20);
  assert.deepEqual([s.state.skim, s.state.voice.playing, s.state.voiceAt], [true, true, 2]);
  s.setSkim(false);
  s.pause();
  tap(20);
  assert.deepEqual([s.state.skim, s.state.voice.playing], [true, false], "a paused voice stays paused");
  s.setSkim(false);
  tap(20, { double: true });
  await say(1);
  assert.deepEqual([s.state.skim, s.state.voice.playing, s.state.voiceAt], [false, true, 20]);
  tap(30, { mouse: true });
  await say(1);
  assert.equal(s.state.voiceAt, 30);
  tap(-1, { double: true });
  assert.equal(s.state.skim, true, "beside the words: the controls");
});

test("listening to a finished document reads the page, not its last word", async () => {
  db.place.text = { lastWordIndex: 599, progress: 1, positionAt: "2026-12-24T10:00:00.000Z", lastOpenedAt: "2026-12-24T10:00:00.000Z" };
  const { s } = await openAs("text");
  assert.equal(s.state.position, 599);
  s.listen();
  await say(1);
  assert.equal(s.state.voiceAt, s.state.first);
  assert.ok(s.state.first < 599);
});

test("highlights find their words again when the document was processed again", async () => {
  const { s } = await openAs("text");
  select(s, 30, 33);
  s.highlight("blue");
  await pass(1600);
  s.stop();
  await settle();
  db.docs.text = { ...db.docs.text, body: `${sentence("new", 10)}\n\n${db.docs.text.body}`, ingestFinishedAt: "2026-12-25T09:00:00.000Z" };
  const again = await openAs("text");
  await pass(100);
  assert.deepEqual([again.s.state.marks[0].wordStart, again.s.state.marks[0].wordEnd], [40, 43]);
});

// ---- the rest -----------------------------------------------------------------------------------

test("an answer belongs to the document it was asked about (EXA-12)", async () => {
  const { s } = await openAs("text");
  const answer = s.ask("Why?");
  await openAs("book");
  await answer;
  const [m] = appStore.getState().reader.messages;
  assert.deepEqual([m.documentId, m.answer, m.sources[0].page], ["text", "Because.", 3]);
});

test("a summary belongs to the document it was made from, whatever is open when it comes (EXB-22)", async () => {
  await openAs("text");
  const making = Study.make("text", "summary", "A paper");
  assert.equal(Study.studyOf("text").summary.busy, true);
  await openAs("book");
  await making;
  assert.deepEqual([Study.studyOf("text").summary.result.text, Study.studyOf("book").summary], ["Because.", {}]);
  assert.equal(shown.at(-1).text1, "Your summary is ready");
});

test("after a sign-out no copy is left, but what the server hasn't got", async () => {
  const { s, page } = await openAs("text");
  await pass(1600);
  db.offline = true;
  page.turn();
  await pass(1600);
  assert.ok(await O.savedDocument("text"));
  appStore.dispatch(A.resetAuth());
  await settle();
  assert.equal(S.openNow(), null);
  assert.equal(s.life.signal.aborted, true);
  assert.deepEqual([...disk.keys()], ["file:///data/files/np/places/text.json"]);
});

test("a chapter its book names and doesn't have is a page that says so; reading goes on after it", async () => {
  const answer = server.handler;
  server.handler = async (r) => (r.url.endsWith("c2.xhtml") ? { status: 404, data: { error: "no such file" } } : answer(r));
  const { s } = await openAs("book");
  const { xhtml: shows } = await s.state.book.chapter(1);
  const { words } = await s.state.book.loadStream(packPosition(1, 0));
  assert.deepEqual([shows.includes("missing from the book"), words.join(" ")], [true, "This part is missing from the book’s file."]);
  await pass(1600);
  for (let i = 0; i < 12; i += 1) await pass(100);
  assert.equal((await O.savedDocument("book")).complete, true, "and the book can still be kept");
});

/** The server's answers wait until the returned function is called. */
function holding(which) {
  const answer = server.handler;
  let go;
  const held = new Promise((r) => (go = r));
  server.handler = async (r) => {
    const a = await answer(r);
    if (which(r)) await held;
    return a;
  };
  return go;
}

test("answers for the last person write nothing among the next one's files", async () => {
  const { s, page } = await openAs("text");
  const go = holding((r) => r.method === "PATCH" || /annotations|ask|query/.test(r.url));
  select(s, 3, 5);
  s.highlight("green");
  page.turn();
  await pass(1600);
  s.ask("Why?");
  await settle();
  assert.ok(server.requests.some((r) => r.method === "PATCH") && server.requests.some((r) => /annotations/.test(r.url)), "all of them are on their way");
  appStore.dispatch(A.resetAuth());
  await phone.use("b");
  go();
  await settle(20);
  assert.deepEqual([...disk.keys()].filter((k) => k.includes("@b")), []);
  assert.deepEqual(appStore.getState().reader.messages, []);
  await phone.use("ryx");
});

test("a copy that is being made when the person signs out isn't left behind", async () => {
  const go = holding((r) => r.url.endsWith("c3.xhtml"));
  const kept = keepNow({ id: "book", type: "epub", title: "A book", ingestFinishedAt: "2026-12-01T00:00:00.000Z" });
  await pass(300);
  const copies = () => [...disk.keys()].filter((k) => k.includes("np/documents"));
  assert.ok(copies().length > 1);
  appStore.dispatch(A.resetAuth());
  await settle();
  go();
  await pass(300);
  assert.deepEqual([await kept, copies()], [null, []]);
});

test("a link in a book stays in it; one that leads out is said first", async () => {
  const { s } = await openAs("book");
  const { Linking } = await import("react-native");
  const base = "http://np.test/api/documents/book/epub/t/pass/OPS/";
  s.onPage({ type: "link", href: `${base}c3.xhtml#n1`, external: false });
  assert.equal(s.state.position, packPosition(2, 0));
  assert.equal(s.state.back, 0);
  s.onPage({ type: "link", href: "https://user@evil.example/login", external: true });
  assert.deepEqual([Linking.opened.length, shown.at(-1).text1], [0, "This link leads to evil.example"]);
  s.onPage({ type: "link", href: "intent://pay", external: true });
  s.onPage({ type: "link", href: "javascript:alert(1)", external: true });
  assert.equal(shown.length, 1);
});

test("the one voice of an older version goes on reading its own language", async () => {
  voice.list = [{ identifier: "de-x", name: "de-x", language: "de-DE" }, { identifier: "it-x", name: "it-x", language: "it-IT" }];
  appStore.dispatch(U.hydrateUi({ voiceId: "it-x" }));
  await settle();
  assert.deepEqual([appStore.getState().ui.voices, appStore.getState().ui.voiceId], [{ it: "it-x" }, null]);
});

test("in a browser on the server's own address a book's address is still a whole one", () => {
  assert.equal(net.whole("/api/documents/b/epub/t/x/OPS/", "https://np.test/reader?id=b"), "https://np.test/api/documents/b/epub/t/x/OPS/");
  assert.equal(net.whole("http://10.0.0.5:4000/api/x", "https://np.test/"), "http://10.0.0.5:4000/api/x");
  assert.equal(net.whole("http://np.test/api/x", undefined), "http://np.test/api/x");
});

test("a note that is being typed is written down when the app goes to the background", async () => {
  const { s } = await openAs("text");
  select(s, 3, 5);
  s.editNote();
  const { mark } = s.state.selection;
  const end = s.typing(() => s.saveNote(mark, "half a tho"));
  AppState.emit("background");
  await settle();
  assert.equal(s.marks.all.find((a) => a.id === mark).note, "half a tho");
  assert.ok(server.requests.some((r) => r.url.endsWith("annotations/sync") && JSON.stringify(r.body).includes("half a tho")), "and sent");
  AppState.emit("active");
  end();
  s.stop();
});

test("a book's style sheet from anywhere costs nothing, and its files are found", async () => {
  const { filesIn } = await import("../src/reader/bookFiles.js");
  for (const css of [`@import x${" ".repeat(200000)}`, "@import x ".repeat(20000), `url(${" ".repeat(200000)}`, "url( ".repeat(40000)]) {
    const t0 = process.hrtime.bigint();
    filesIn("Styles/a.css", css);
    assert.ok(Number(process.hrtime.bigint() - t0) / 1e6 < 1500, css.slice(0, 12));
  }
  assert.deepEqual(filesIn("Styles/a.css", '@import url("b.css") screen; p { background: url( ../Images/p.png ) }').sort(), ["Images/p.png", "Styles/b.css"]);
});
