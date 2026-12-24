// The reader's shared rules. Run: npm test (in packages/reader)
import assert from "node:assert/strict";
import { test } from "node:test";
import * as R from "../src/index.js";

const NOW = "2026-12-24T18:00:00.000Z";
const T = (min) => new Date(Date.parse(NOW) + min * 60000).toISOString();
const words = (n, f = (i) => `w${i}`) => Array.from({ length: n }, (_, i) => f(i));

const book = R.buildTimeline({ kind: "epub", chapters: [{ words: 0 }, { words: 1000 }, { words: 500 }, { words: 2500 }] });
const paper = R.buildTimeline({ kind: "text", chapters: [{ words: 300 }, { words: 0 }, { words: 700 }] });

test("positions pack a chapter and a word and come back", () => {
  assert.equal(R.packPosition(3, 41), 3000041);
  assert.deepEqual(R.unpackPosition(3000041), { chapter: 3, word: 41 });
  assert.deepEqual(R.unpackPosition(-5), { chapter: 0, word: 0 });
});

test("the timeline: every offset maps to a position and back", () => {
  assert.equal(book.total, 4001, "an empty chapter still takes one place");
  for (const t of [book, paper]) {
    for (let o = 0; o < t.total; o++) assert.equal(R.offsetOf(t, R.positionAt(t, o)), o);
  }
  assert.equal(R.offsetOf(book, R.packPosition(1, 99999)), 1000, "past a chapter's end is its last word");
  assert.equal(R.offsetOf(book, R.packPosition(99, 0)), 4000, "past the book is its last word");
  assert.equal(R.chapterOf(paper, 300), 2, "an empty section never owns a word");
  assert.equal(R.fractionOf(book, 0), 0);
  assert.equal(R.fractionOf(book, R.positionAtFraction(book, 1)), 1);
  const none = R.buildTimeline({ kind: "text", chapters: [] });
  assert.deepEqual([R.offsetOf(none, 5), R.positionAt(none, 5), R.fractionOf(none, 5), R.chapterOf(none, 0)], [0, 0, 0, 0]);
});

test("printed pages: numbers from the document, whatever the screen", () => {
  const pages = R.buildPages(paper, { anchors: [{ page: 1, position: 0 }, { page: 2, position: 210 }, { page: 4, position: 640 }], pageCount: 6 });
  assert.equal(pages.real, true);
  assert.equal(R.pageText(paper, pages, 0), "Page 1 of 6");
  assert.equal(R.pageText(paper, pages, 209), "Page 1 of 6");
  assert.equal(R.pageText(paper, pages, 210), "Page 2 of 6");
  assert.equal(R.pageText(paper, pages, 999), "Page 4 of 6");
  assert.equal(R.positionOfPage(paper, pages, "2"), 210);
  assert.equal(R.positionOfPage(paper, pages, 3), 210, "a page with no text of its own opens the one before");
  assert.equal(R.positionOfPage(paper, pages, 7), null);
  assert.equal(R.positionOfPage(paper, pages, "x"), null);
});

test("printed pages in roman numerals, from an EPUB's page list", () => {
  const pages = R.buildPages(book, {
    anchors: [{ page: "ix", position: R.packPosition(0, 0) }, { page: "x", position: R.packPosition(1, 500) }, { page: "1", position: R.packPosition(2, 0) }, { page: "2", position: R.packPosition(3, 10) }],
  });
  assert.equal(R.pageLabelAt(book, pages, R.packPosition(1, 600)), "x");
  assert.equal(R.pageText(book, pages, R.packPosition(3, 9)), "Page 1 of 2");
  assert.equal(R.positionOfPage(book, pages, "X"), R.packPosition(1, 500));
});

test("counted pages: 250 words each, and going to a page lands on it", () => {
  const pages = R.buildPages(book);
  assert.deepEqual([pages.real, pages.count, pages.last], [false, 17, "17"]);
  for (let n = 1; n <= pages.count; n++) assert.equal(R.pageLabelAt(book, pages, R.positionOfPage(book, pages, n)), String(n));
  assert.equal(R.positionOfPage(book, pages, 18), null);
  assert.equal(R.buildPages(book, { anchors: [{ page: 1, position: 0 }] }).real, false, "one anchor isn't pagination");
});

test("time left", () => {
  assert.equal(R.wordsLeftInChapter(book, R.packPosition(1, 0)), 999);
  assert.equal(R.wordsLeftInChapter(book, R.packPosition(1, 999)), 0);
  assert.equal(R.wordsLeftInBook(book, R.packPosition(3, 2499)), 0);
  assert.equal(R.durationText(100, 180), "<1 min");
  assert.equal(R.durationText(720, 180), "4 min");
  assert.equal(R.durationText(180 * 65, 180), "1 h 5 min");
  assert.equal(R.durationText(180 * 120, 180), "2 h");
  assert.equal(R.durationText(180 * 60 * 14, 180), "14 h");
  assert.equal(R.durationText(1000, NaN), "6 min");
});

test("search: accents, ligatures, curly quotes and punctuation don't matter", () => {
  const text = "The Schrödinger equation (Schrodinger’s, in ASCII) for entangled photons, and e\u0301tale: the ﬁeld of biphotons.".split(" ");
  const ix = R.searchIndex(text);
  assert.deepEqual(R.searchWords(ix, "schrodinger").map((h) => h.start), [1, 3]);
  assert.deepEqual(R.searchWords(ix, "Schrödinger Equation"), [{ start: 1, end: 2 }]);
  assert.deepEqual(R.searchWords(ix, "tangled phot"), [{ start: 7, end: 8 }]);
  assert.deepEqual(R.searchWords(ix, "photon").map((h) => h.start), [8, 14]);
  assert.deepEqual(R.searchWords(ix, "etale field").length, 0, "words must follow each other");
  assert.deepEqual(R.searchWords(ix, "field").length, 1, "the ﬁ ligature is f and i");
  assert.deepEqual(R.searchWords(ix, "  ,.  "), []);
  assert.equal(R.searchWords(R.searchIndex(words(1000, () => "a")), "a", 50).length, 50);
  assert.deepEqual(R.snippet(text, 7, 8, 2), { before: "… ASCII) for", match: "entangled photons,", after: "and étale: …".normalize("NFD") });
});

test("search stays fast on a long book", () => {
  const ix = R.searchIndex(words(400000, (i) => (i % 7 ? "light" : "quantum")));
  const t0 = performance.now();
  R.searchWords(ix, "quantum light light light light light light nothing");
  assert.ok(performance.now() - t0 < 1500);
});

const hl = (id, s, e, extra = {}) => R.normalizeAnnotation({ id, kind: "highlight", wordStart: s, wordEnd: e, color: "yellow", excerpt: "x", note: "", createdAt: T(-60), updatedAt: T(-60), ...extra });
const excerptOf = (s, e) => `words ${s}-${e}`;

test("highlights never overlap: highlighting over others joins them and keeps their notes", () => {
  const items = [hl("a", 10, 20, { note: "first" }), hl("b", 25, 30, { note: "second", createdAt: T(-90) }), hl("c", 40, 50)];
  const { items: next, id } = R.addHighlight(items, { id: "new", wordStart: 28, wordEnd: 18, color: "blue" }, NOW, excerptOf);
  const live = R.liveAnnotations(next);
  assert.equal(id, "b", "the oldest one stays");
  assert.deepEqual(live.map((a) => [a.id, a.wordStart, a.wordEnd, a.color, a.note, a.excerpt]), [
    ["b", 10, 30, "blue", "first\n\nsecond", "words 10-30"],
    ["c", 40, 50, "yellow", "", "x"],
  ]);
  const gone = next.find((a) => a.id === "a");
  assert.equal(gone.deletedAt, NOW);
  assert.deepEqual([gone.excerpt, gone.note], ["", ""], "a deleted one keeps none of its text");
});

test("a joined highlight that reaches another one takes it too", () => {
  const items = [hl("a", 10, 30), hl("b", 28, 45), hl("c", 44, 60)];
  const { items: next } = R.addHighlight(items, { id: "n", wordStart: 5, wordEnd: 12, color: "green" }, NOW, excerptOf);
  assert.deepEqual(R.liveAnnotations(next).map((a) => [a.wordStart, a.wordEnd]), [[5, 60]]);
});

test("a highlight in another chapter is never touched", () => {
  const items = [hl("a", R.packPosition(1, 0), R.packPosition(1, 5))];
  const { items: next } = R.addHighlight(items, { id: "n", wordStart: R.packPosition(2, 0), wordEnd: R.packPosition(2, 5), color: "green" }, NOW, excerptOf);
  assert.equal(R.liveAnnotations(next).length, 2);
});

test("bookmarks: on, off, and only for the page in view", () => {
  let r = R.toggleBookmark([], { id: "b1", start: 100, end: 180, excerpt: "A page", page: 3 }, NOW);
  assert.equal(r.added, true);
  assert.deepEqual([r.items[0].wordStart, r.items[0].wordEnd, r.items[0].page], [100, 100, "3"]);
  assert.equal(R.bookmarksIn(r.items, 0, 99).length, 0);
  // Another text size: the page now starts earlier, but still shows the bookmark.
  assert.equal(R.bookmarksIn(r.items, 60, 140).length, 1);
  r = R.toggleBookmark(r.items, { id: "b2", start: 60, end: 140 }, T(1));
  assert.equal(r.added, false);
  assert.equal(R.liveAnnotations(r.items).length, 0);
});

test("merging two devices: any order gives the same result, and a deletion holds", () => {
  const a = [hl("1", 1, 2, { note: "phone", updatedAt: T(5) }), hl("2", 5, 6)];
  const b = [hl("1", 1, 2, { note: "laptop", updatedAt: T(3) }), ...R.deleteAnnotation([hl("2", 5, 6)], "2", T(1)), hl("3", 9, 9)];
  const ab = R.mergeAnnotations(a, b);
  assert.deepEqual(ab, R.mergeAnnotations(b, a));
  assert.deepEqual(ab, R.mergeAnnotations(ab, a), "merging again changes nothing");
  assert.deepEqual(R.liveAnnotations(ab).map((x) => [x.id, x.note]), [["1", "phone"], ["3", ""]]);
});

test("merge is associative over random histories", () => {
  let seed = 7;
  const rnd = (n) => ((seed = (seed * 1103515245 + 12345) & 0x7fffffff) >> 8) % n;
  const random = () =>
    Array.from({ length: 6 }, () => {
      const base = hl(`id${rnd(4)}`, rnd(50), 50 + rnd(20), { note: `n${rnd(3)}`, color: ["yellow", "blue"][rnd(2)], updatedAt: T(rnd(4)) });
      return rnd(4) === 0 ? R.deleteAnnotation([base], base.id, T(rnd(5)))[0] : base;
    });
  for (let i = 0; i < 400; i++) {
    const [a, b, c] = [random(), random(), random()];
    assert.deepEqual(R.mergeAnnotations(R.mergeAnnotations(a, b), c), R.mergeAnnotations(a, R.mergeAnnotations(b, c)));
    assert.deepEqual(R.mergeAnnotations(a, b), R.mergeAnnotations(b, a));
  }
});

test("a change always beats the copy it was made from, even with a slow clock", () => {
  const ahead = hl("a", 1, 2, { updatedAt: T(30) });
  const [edited] = R.editAnnotation([ahead], "a", { note: "edited" }, NOW);
  assert.ok(edited.updatedAt > ahead.updatedAt);
  assert.equal(R.mergeAnnotations([ahead], [edited])[0].note, "edited");
  const [gone] = R.deleteAnnotation([ahead], "a", NOW);
  assert.ok(R.mergeAnnotations([ahead], [gone])[0].deletedAt);
});

test("what comes from outside is cleaned", () => {
  assert.equal(R.normalizeAnnotation({ id: "../x", kind: "highlight", wordStart: 1, updatedAt: NOW }), null);
  assert.equal(R.normalizeAnnotation({ id: "a", kind: "script", wordStart: 1, updatedAt: NOW }), null);
  assert.equal(R.normalizeAnnotation({ id: "a", kind: "highlight", wordStart: 1.5, updatedAt: NOW }), null);
  assert.equal(R.normalizeAnnotation({ id: "a", kind: "highlight", wordStart: 1, updatedAt: "yesterday" }), null);
  const a = R.normalizeAnnotation({ id: "a", kind: "highlight", wordStart: 9, wordEnd: 3, color: "#F5C451", note: `${"n".repeat(3999)}😀`, updatedAt: NOW, evil: 1 });
  assert.equal(a.wordEnd, 9);
  assert.equal(a.color, "yellow");
  assert.equal(a.note.length, 3999, "never half an emoji");
  assert.equal("evil" in a, false);
});

test("colours stored by older apps find their name", () => {
  for (const [hex, name] of [["#FFD84D", "yellow"], ["#7DDC92", "green"], ["#8CC2FF", "blue"], ["#FF7A8A", "pink"], ["#E0115F", "pink"], ["#808080", "yellow"], ["ruby", "yellow"]]) assert.equal(R.highlightName(hex), name, hex);
});

test("re-anchoring finds a highlight whose words moved, the nearest match first", () => {
  const text = [...words(50), ..."the photon pair is entangled".split(" "), ...words(50), ..."the photon pair is entangled".split(" "), ...words(5)];
  const ann = { start: 50, end: 54, excerpt: "the photon pair is entangled" };
  assert.deepEqual(R.reanchor(text, ann), { start: 50, end: 54, moved: false });
  assert.deepEqual(R.reanchor(["new", "words", ...text], ann), { start: 52, end: 56, moved: true });
  assert.deepEqual(R.reanchor(text, { ...ann, start: 100, end: 104 }), { start: 105, end: 109, moved: true });
  assert.equal(R.reanchor(words(200), ann), null, "gone");
  assert.deepEqual(R.reanchor(text, { start: 3, end: 5, excerpt: "" }), { start: 3, end: 5, moved: false });
  assert.equal(R.reanchor([], ann), null);
  assert.deepEqual(R.reanchor(text, { ...ann, start: 9999, end: 10003 }), { start: 105, end: 109, moved: true }, "the document got shorter");
});

test("night warmth follows the evening and keeps the contrast", () => {
  assert.deepEqual([12 * 60, 18 * 60 + 30, 20 * 60 + 15, 22 * 60, 3 * 60, 6 * 60 + 30, 7 * 60 + 30].map(R.nightWarmth), [0, 0, 0.5, 1, 1, 0.5, 0]);
  assert.equal(R.warmColor("#FFFFFF", 0), "#FFFFFF");
  assert.equal(R.warmColor("#FFFFFF", 1), "#FFE8B3");
  assert.equal(R.warmColor("not a colour", 1), "not a colour");
  const lum = (hex) => {
    const n = parseInt(hex.slice(1), 16);
    const f = (v) => ((v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
    return 0.2126 * f(n >> 16) + 0.7152 * f((n >> 8) & 255) + 0.0722 * f(n & 255);
  };
  const ratio = (a, b) => (Math.max(lum(a), lum(b)) + 0.05) / (Math.min(lum(a), lum(b)) + 0.05);
  for (const [bg, fg] of [["#FFFFFF", "#1B1B1F"], ["#F5ECD9", "#3B2F22"], ["#131313", "#E2E2E2"], ["#000000", "#D0D0D0"]]) {
    assert.ok(ratio(R.warmColor(bg, 1), R.warmColor(fg, 1)) >= 4.5, `${bg} ${fg}`);
  }
  // Highlighted words stay readable on both kinds of page.
  for (const h of R.HIGHLIGHTS) {
    assert.ok(ratio(h.light, "#1B1B1F") >= 4.5, h.name);
    assert.ok(ratio(h.dark, "#E2E2E2") >= 4.5, h.name);
    assert.ok(ratio(h.ink, "#FFFFFF") >= 3, h.name);
    assert.ok(ratio(h.inkDark, "#131313") >= 3, h.name);
  }
});

test("the status line and its modes", () => {
  const pages = R.buildPages(book);
  const p = R.packPosition(1, 100);
  assert.equal(R.statusText(book, pages, p, 180, "page"), "Page 1 of 17");
  assert.equal(R.statusText(book, pages, p, 180, "chapter"), "5 min left in chapter");
  assert.equal(R.statusText(book, pages, p, 180, "book"), "22 min left in book");
  assert.equal(R.statusText(book, pages, p, 180, "percent"), "2%");
  assert.equal(R.statusText(book, pages, p, 180, "none"), "");
  let mode = "page";
  const seen = [];
  for (let i = 0; i < 5; i++) seen.push((mode = R.nextStatus(mode)));
  assert.deepEqual(seen, ["chapter", "book", "percent", "none", "page"]);
  assert.equal(R.nextStatus("nonsense"), "page");
  assert.equal(R.percentOf(book, R.positionAt(book, book.total - 2)), 99, "100 % only at the end");
  assert.equal(R.percentOf(book, R.positionAt(book, book.total - 1)), 100);
});

test("two places: the later one wins, whichever side it comes from", () => {
  const a = { position: 10, at: T(0) };
  const b = { position: 900, at: T(-1) };
  assert.equal(R.newerPlace(a, b), a);
  assert.equal(R.newerPlace(b, a), a);
  assert.equal(R.newerPlace(null, b), b);
  assert.equal(R.newerPlace(a, null), a);
  assert.equal(R.newerPlace(null, null), null);
  assert.equal(R.newerPlace({ position: 5, at: "?" }, b), b);
  assert.deepEqual(R.newerPlace({ position: 5, at: T(0) }, a), a, "same moment: the further one");
});

test("catch me up is offered after a day away, in the middle of something", () => {
  const ask = (hours, fraction) => R.offerRecap({ lastReadAt: T(-60 * hours), now: NOW, fraction });
  assert.deepEqual([ask(19.9, 0.4), ask(20, 0.4), ask(200, 0.02), ask(200, 0.99), ask(200, 0.05)], [false, true, false, false, true]);
  assert.equal(R.offerRecap({ lastReadAt: null, now: NOW, fraction: 0.4 }), false);
});

test("reader settings: anything stored comes out complete and in range", () => {
  assert.deepEqual(R.normalizeReaderSettings(null), R.READER_DEFAULTS);
  const s = R.normalizeReaderSettings({ font: "comic", size: 99, lineHeight: 1.234, letterSpacing: 0.031, page: "sepia", ruler: "yes", follow: false, layout: "two" });
  assert.deepEqual([s.font, s.size, s.lineHeight, s.letterSpacing, s.page, s.ruler, s.follow, s.layout], ["skin", 40, 1.2, 0.04, "sepia", false, false, "two"]);
  assert.deepEqual(R.normalizeReaderSettings(s), s);
  for (const [k, v] of Object.entries(R.READER_DEFAULTS)) if (Array.isArray(R.READER_OPTIONS[k])) assert.ok(R.READER_OPTIONS[k].includes(v), k);
  assert.equal(R.wordSpacing(0.12), 0.16);
});

test("page colours are the design tokens' and read at AA, warm or not", async () => {
  const K = await import("../../tokens/src/index.js");
  const ratio = (a, b) => K.contrastRatio(K.hexToRgb(a), K.hexToRgb(b));
  const c = Object.fromEntries(R.PAGE_COLOURS.map((x) => [x.name, x]));
  const from = (t, bg = t.surface) => [bg, t.onSurface, t.onSurfaceVariant];
  const got = (x) => [x.background, x.text, x.dim];
  assert.deepEqual(got(c.paper), from(K.CLASSIC_THEMES.light));
  assert.deepEqual(got(c.sepia), from(K.CLASSIC_THEMES.sepia));
  assert.deepEqual(got(c.dusk), from(K.SIGNAL_BASES.Warm));
  assert.deepEqual(got(c.night), from(K.CLASSIC_THEMES.dark, K.CLASSIC_THEMES.dark.surfaceLowest));
  for (const x of R.PAGE_COLOURS.slice(1)) {
    for (const w of [0, 1]) {
      assert.ok(ratio(R.warmColor(x.text, w), R.warmColor(x.background, w)) >= 7, `${x.name} text`);
      assert.ok(ratio(R.warmColor(x.dim, w), R.warmColor(x.background, w)) >= 4.5, `${x.name} dim`);
      for (const h of R.HIGHLIGHTS) {
        assert.ok(ratio(R.warmColor(x.text, w), R.warmColor(x.dark ? h.dark : h.light, w)) >= 4.5, `${x.name} on ${h.name}`);
        assert.ok(ratio(R.warmColor(x.dark ? h.inkDark : h.ink, w), R.warmColor(x.background, w)) >= 3, `${h.name} line on ${x.name}`);
      }
    }
  }
});

test("page layout: a phone, a tablet each way round, a desktop, a tiny window", () => {
  const at = (width, height, extra = {}) => R.pageLayout({ width, height, size: 20, ...extra });
  const phone = at(412, 860);
  assert.deepEqual([phone.columns, phone.margin, phone.columnWidth], [1, 27, 358]);
  assert.equal(at(1180, 820).columns, 2, "a tablet on its side");
  assert.equal(at(820, 1180).columns, 1, "a tablet upright");
  assert.equal(at(820, 1180).columnWidth, 680, "never longer than about 68 letters");
  assert.equal(at(1180, 820, { size: 30 }).columns, 1, "bigger type goes back to one column");
  assert.equal(at(1180, 820, { layout: "one" }).columns, 1);
  assert.equal(at(700, 900, { layout: "two" }).columns, 2);
  assert.equal(at(360, 780, { layout: "two" }).columns, 1, "two columns that can't hold words are refused");
  assert.equal(at(1180, 820, { layout: "scroll" }).scroll, true);
  for (const width of [120, 320, 360, 600, 840, 1024, 1440, 2560]) {
    for (const size of [14, 20, 40]) {
      for (const margins of R.READER_OPTIONS.margins) {
        for (const layout of R.READER_OPTIONS.layout) {
          const l = R.pageLayout({ width, height: 800, size, margins, layout });
          const used = l.columns * l.columnWidth + (l.columns - 1) * l.gap + 2 * l.margin;
          assert.ok(used <= width && used >= width - 1, `${width} ${size} ${margins} ${layout}`);
          assert.ok(l.columnWidth >= 60);
        }
      }
    }
  }
});

test("notes come out as Markdown, in reading order, under their chapters", () => {
  const items = [
    hl("b", 50, 60, { excerpt: "second  words", note: "why?\ncheck", page: "4", color: "blue" }),
    hl("a", 1, 2, { excerpt: "first" }),
    R.normalizeAnnotation({ id: "c", kind: "bookmark", wordStart: 20, page: "2", excerpt: "A page", updatedAt: NOW }),
    ...R.deleteAnnotation([hl("d", 5, 6)], "d", NOW),
  ];
  assert.equal(
    R.annotationsMarkdown({ title: "A\nBook", author: "Someone" }, items, (a) => (a.wordStart < 30 ? "One" : "Two")),
    "# A Book\n\nSomeone\n\n## One\n\n> first\n\nYellow\n\n- Bookmark (page 2): A page\n\n## Two\n\n> second words\n\nBlue (page 4)\n\nwhy?\ncheck\n",
  );
});
