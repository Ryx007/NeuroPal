// The cross-language contract: what packages/reader answers for a wide set of
// inputs. The Dart and Swift ports run every one of these.
import * as R from "../src/index.js";

let seed = 20261224;
const rnd = (n) => {
  seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff;
  return (seed >>> 8) % n;
};
const NOW = "2026-12-24T18:00:00.000Z";
const T = (min) => new Date(Date.parse(NOW) + min * 60000).toISOString();
const excerptOf = (s, e) => `words ${s}-${e}`; // the ports use the same words

export function buildCases() {
  seed = 20261224;
  const books = [
    { kind: "epub", chapters: [{ words: 0 }, { words: 1000 }, { words: 500 }, { words: 2500 }] },
    { kind: "epub", chapters: [{ words: 1 }] },
    { kind: "epub", chapters: Array.from({ length: 30 }, () => ({ words: rnd(6000) })) },
    { kind: "text", chapters: [{ words: 300 }, { words: 0 }, { words: 700 }] },
    { kind: "text", chapters: [] },
    { kind: "text", chapters: [{ words: 84211 }] },
  ];
  const timelines = books.map((input) => {
    const t = R.buildTimeline(input);
    const positions = [0, 1, 249, 250, 299, 300, 999, 1000, 1500000, 3000041, 99000000, -4];
    for (let i = 0; i < 24; i++) positions.push(input.kind === "epub" ? R.packPosition(rnd(32), rnd(6500)) : rnd(90000));
    const offsets = [0, 1, t.total - 1, t.total, -3, ...Array.from({ length: 12 }, () => rnd(Math.max(1, t.total)))];
    return {
      input,
      lengths: t.lengths,
      starts: t.starts,
      total: t.total,
      positions: positions.map((position) => ({
        position,
        offset: R.offsetOf(t, position),
        chapter: R.chapterOf(t, position),
        fraction: R.fractionOf(t, position),
        percent: R.percentOf(t, position),
        chapterLeft: R.wordsLeftInChapter(t, position),
        bookLeft: R.wordsLeftInBook(t, position),
      })),
      offsets: offsets.map((offset) => ({ offset, position: R.positionAt(t, offset) })),
      fractions: [0, 0.001, 0.25, 0.5, 0.999, 1, -1, 2].map((fraction) => ({ fraction, position: R.positionAtFraction(t, fraction) })),
    };
  });

  const pageSets = [
    { book: 0, anchors: [], pageCount: 0 },
    { book: 3, anchors: [{ page: 1, position: 0 }, { page: 2, position: 210 }, { page: 4, position: 640 }], pageCount: 6 },
    { book: 3, anchors: [{ page: 1, position: 0 }], pageCount: 6 },
    { book: 0, anchors: [{ page: "ix", position: 0 }, { page: "x", position: R.packPosition(1, 500) }, { page: "1", position: R.packPosition(2, 0) }, { page: "2", position: R.packPosition(3, 10) }], pageCount: 0 },
    { book: 0, anchors: [{ page: "A1", position: 0 }, { page: "A1", position: 5 }, { page: "A2", position: R.packPosition(3, 10) }, { page: " ", position: 3 }], pageCount: 0 },
    { book: 5, anchors: Array.from({ length: 212 }, (_, i) => ({ page: i + 1, position: i * 397 })), pageCount: 212 },
    { book: 5, anchors: [], pageCount: 212 },
    { book: 4, anchors: [{ page: 1, position: 0 }, { page: 2, position: 3 }], pageCount: 2 },
  ];
  const pages = pageSets.map(({ book, anchors, pageCount }) => {
    const t = R.buildTimeline(books[book]);
    const p = R.buildPages(t, { anchors, pageCount });
    const at = [0, 1, 5, 209, 210, 250, 639, 640, 999, 1000500, 1000600, 2000000, 3000009, 3000010, 84210, 50000];
    return {
      book,
      anchors,
      pageCount,
      result: p,
      at: at.map((position) => ({ position, label: R.pageLabelAt(t, p, position), text: R.pageText(t, p, position) })),
      goTo: ["1", "2", "3", "4", "6", "7", "17", "18", "212", "213", "0", "-1", "x", "X", "ix", "a2", " 2 ", "", "1.5"].map((label) => ({ label, position: R.positionOfPage(t, p, label) })),
      status: R.STATUS_MODES.flatMap((mode) => [1000100, 640, 84000].map((position) => ({ mode, position, wpm: 180, text: R.statusText(t, p, position, 180, mode) }))),
    };
  });

  const durations = [[0, 180], [100, 180], [179, 180], [180, 180], [269, 180], [270, 180], [10700, 180], [11700, 180], [21600, 180], [107700, 180], [108000, 180], [114000, 180], [151200, 180], [500, 10], [1000, 450]].map(
    ([words, wpm]) => ({ words, wpm, text: R.durationText(words, wpm) }),
  );
  const statuses = ["page", "chapter", "book", "percent", "none", "nonsense"].map((mode) => ({ mode, next: R.nextStatus(mode) }));

  const places = [
    [{ position: 10, at: T(0) }, { position: 900, at: T(-1) }],
    [{ position: 10, at: T(0) }, { position: 900, at: T(0) }],
    [null, { position: 900, at: T(-1) }],
    [{ position: 10, at: T(0) }, null],
    [{ position: 5, at: "?" }, { position: 6, at: T(0) }],
    [{ position: 5, at: "?" }, null],
    [null, null],
  ].map(([a, b]) => ({ a, b, out: R.newerPlace(a, b) }));
  const recaps = [[19.9, 0.4], [20, 0.4], [200, 0.02], [200, 0.99], [200, 0.05], [72, 0.98], [72, 0.9799]].map(([hours, fraction]) => {
    const lastReadAt = T(-60 * hours);
    return { lastReadAt, now: NOW, fraction, out: R.offerRecap({ lastReadAt, now: NOW, fraction }) };
  });
  recaps.push({ lastReadAt: "never", now: NOW, fraction: 0.5, out: false });

  const strange = [
    "Schrödinger’s", "(Schrodinger's,", "ÉTALE", "e\u0301tale", "ﬁeld", "ﬃ", "Straße", "ẞ", "Łódź", "Ångström", "Ðð", "Þórr", "ΨΣΑΣ", "ψυχής", "Дом", "naïve—yet", "co\u00adoperate", "zero\u200bwidth",
    "“quoted”", "‘it’s’", "…", "—", "=", "H₂O", "10⁻⁹", "α/β", "|ψ⟩", "«guillemets»", "¿Qué?", "日本語。", "「量子」", "Ⅳ", "x²", "½", "😀", "a😀b", "[12],", "e.g.", "", "   ", "Ǽsir", "ŉ",
  ];
  const fold = strange.map((input) => ({ input, folded: R.foldText(input), word: R.searchWord(input) }));

  const prose =
    "The Schrödinger equation (Schrodinger’s, in ASCII) for entangled photons, and étale: the ﬁeld of biphotons. " +
    "Quantum — not classical — light = photons , really ; entangled photons again : light light light";
  const words = prose.split(" ");
  const index = R.searchIndex(words);
  const queries = ["schrodinger", "Schrödinger Equation", "tangled phot", "photon", "field", "etale field", "quantum not classical", "light photons", "light light", "  ,.  ", "", "light", "again light", "not classical light photons really entangled", "zzz", "photons really", "A"];
  const search = {
    words,
    index,
    cases: queries.flatMap((query) => [200, 2].map((limit) => ({ query, limit, parsed: R.searchQuery(query), hits: R.searchWords(index, query, limit) }))),
  };
  const snippets = [[7, 8, 2], [0, 0, 3], [words.length - 1, words.length - 1, 3], [5, 20, 0], [3, 1, 2], [-4, 999, 1]].map(([start, end, radius]) => ({ start, end, radius, out: R.snippet(words, start, end, radius) }));

  const colours = ["yellow", "Green", " BLUE ", "pink", "#FFD84D", "#7DDC92", "8CC2FF", "#FF7A8A", "#E0115F", "#808080", "#000000", "ruby", "", null, "#12345", "#F5C451", "#D9A441", "#40E0D0", "#8A2BE2", "#FF0000", "#FF8000"].map((value) => ({ value, name: R.highlightName(value) }));

  const raws = [
    { id: "a", kind: "highlight", wordStart: 9, wordEnd: 3, color: "#F5C451", note: `${"n".repeat(3999)}😀`, excerpt: "  padded  ", updatedAt: NOW },
    { id: "b", kind: "highlight", wordStart: 9, updatedAt: NOW, createdAt: T(-5), page: 12, excerpt: "a\u0000b\u0007c\nd\te" },
    { id: "c", kind: "bookmark", wordStart: 5, wordEnd: 90, color: "blue", note: "x", excerpt: "Page", page: " xiv ", createdAt: NOW },
    { id: "d", kind: "highlight", wordStart: 4, wordEnd: 9, color: "blue", note: "secret", excerpt: "secret", createdAt: T(-9), updatedAt: T(-1), deletedAt: NOW },
    { id: "../x", kind: "highlight", wordStart: 1, updatedAt: NOW },
    { id: "", kind: "highlight", wordStart: 1, updatedAt: NOW },
    { id: "x".repeat(65), kind: "highlight", wordStart: 1, updatedAt: NOW },
    { id: "a", kind: "script", wordStart: 1, updatedAt: NOW },
    { id: "a", kind: "highlight", wordStart: 1.5, updatedAt: NOW },
    { id: "a", kind: "highlight", wordStart: -1, updatedAt: NOW },
    { id: "a", kind: "highlight", updatedAt: NOW },
    { id: "a", kind: "highlight", wordStart: 1, updatedAt: "yesterday" },
    { id: "a", kind: "highlight", wordStart: 1 },
    { id: "e", kind: "highlight", wordStart: 1, wordEnd: "7", color: 4, note: 5, excerpt: null, page: "a page label that is far too long", updatedAt: NOW, deletedAt: "x" },
  ].map((raw) => ({ raw, out: R.normalizeAnnotation(raw) }));

  const ann = (id, s, e, extra = {}) => R.normalizeAnnotation({ id, kind: "highlight", wordStart: s, wordEnd: e, color: "yellow", excerpt: excerptOf(s, e), note: "", createdAt: T(-60), updatedAt: T(-60), ...extra });
  const names = R.HIGHLIGHTS.map((h) => h.name);
  const randomSet = () =>
    Array.from({ length: 5 }, () => {
      const id = `id${rnd(4)}`;
      if (rnd(4) === 0) return R.normalizeAnnotation({ id, kind: "bookmark", wordStart: rnd(300), excerpt: `b${rnd(2)}`, createdAt: T(-60), updatedAt: T(rnd(3)) });
      const base = ann(id, rnd(200), 200 + rnd(60), { note: `n${rnd(3)}`, color: names[rnd(4)], updatedAt: T(rnd(4)) });
      return rnd(4) === 0 ? R.deleteAnnotation([base], id, T(rnd(5)))[0] : base;
    });
  const merges = Array.from({ length: 40 }, () => {
    const a = randomSet();
    const b = randomSet();
    return { a, b, out: R.mergeAnnotations(a, b) };
  });
  merges.push({ a: [{ id: "../bad", kind: "highlight", wordStart: 1, updatedAt: NOW }], b: [], out: [] });

  const starts = [
    [],
    [ann("a", 10, 20, { note: "first" }), ann("b", 25, 30, { note: "second", createdAt: T(-90), page: "3" }), ann("c", 40, 50)],
    [ann("a", 10, 30), ann("b", 28, 45), ann("c", 44, 60)],
    [ann("a", 1000000, 1000005), ann("b", 2000000, 2000005, { note: "same" }), ann("c", 2000007, 2000009, { note: "same" })],
    [ann("a", 10, 20, { updatedAt: T(30) }), R.normalizeAnnotation({ id: "m", kind: "bookmark", wordStart: 12, excerpt: "p", createdAt: T(-60), updatedAt: T(-60) })],
  ];
  const ranges = [
    { id: "new", wordStart: 28, wordEnd: 18, color: "blue" },
    { id: "new", wordStart: 5, wordEnd: 12, color: "green", note: "mine", page: "2" },
    { id: "new", wordStart: 2000001, wordEnd: 2000008, color: "pink" },
    { id: "new", wordStart: 31, wordEnd: 39, color: "#E0115F" },
    { id: "new", wordStart: 21, wordEnd: 24, color: "yellow" },
  ];
  const highlights = starts.flatMap((items) => ranges.map((range) => ({ items, range, now: NOW, out: R.addHighlight(items, range, NOW, excerptOf) })));
  const edits = [
    [starts[1], "a", { color: "pink" }],
    [starts[1], "b", { note: "changed" }],
    [starts[1], "b", { note: "" }],
    [starts[4], "a", { note: "from a slow clock", color: "green" }],
    [starts[1], "nobody", { note: "x" }],
  ].map(([items, id, patch]) => ({ items, id, patch, now: NOW, out: R.editAnnotation(items, id, patch, NOW) }));
  const deletions = [[starts[1], "b"], [starts[4], "a"], [starts[1], "nobody"]].map(([items, id]) => ({ items, id, now: NOW, out: R.deleteAnnotation(items, id, NOW) }));
  const bookmarks = [
    [[], { id: "b1", start: 100, end: 180, excerpt: "A page", page: 3 }],
    [starts[4], { id: "b1", start: 0, end: 50, excerpt: "A page" }],
    [starts[4], { id: "b1", start: 13, end: 50, excerpt: "A page" }],
    [starts[4], { id: "b1", start: 12, end: 12 }],
  ].map(([items, page]) => ({ items, page, now: NOW, on: R.bookmarksIn(items, page.start, page.end).map((a) => a.id), out: R.toggleBookmark(items, page, NOW) }));

  const filler = (n, tag) => Array.from({ length: n }, (_, i) => `${tag}${i}`);
  const line = "the photon — pair is entangled, truly".split(" ");
  const longText = [...filler(50, "a"), ...line, ...filler(50, "b"), ...line, ...filler(5, "c")];
  const mark = { start: 50, end: 56, excerpt: "the photon — pair is entangled, truly" };
  const anchors = [
    [longText, mark],
    [["new", "words", ...longText], mark],
    [longText.slice(3), mark],
    [longText, { ...mark, start: 100, end: 106 }],
    [longText, { ...mark, start: 9999, end: 10005 }],
    [filler(200, "z"), mark],
    [longText, { start: 3, end: 5, excerpt: "" }],
    [longText, { start: 3, end: 500, excerpt: "" }],
    [longText, { start: 900, end: 905, excerpt: "—" }],
    [[], mark],
    [longText, { start: 50, end: 56, excerpt: "THE PHOTON PAIR" }],
  ].map(([list, input]) => ({ words: list, input, out: R.reanchor(list, input) }));

  const minutes = [0, 200, 329, 330, 390, 449, 450, 720, 1109, 1110, 1111, 1215, 1319, 1320, 1439, 1440, -60];
  const warmth = {
    night: minutes.map((m) => ({ minutes: m, out: R.nightWarmth(m) })),
    page: R.READER_OPTIONS.warmth.flatMap((setting) => [720, 1215, 1400].map((m) => ({ setting, minutes: m, out: R.pageWarmth(setting, m) }))),
    colours: ["#FFFFFF", "#fafaf7", "#1A1A1A", "#0E0E0E", "#8CC2FF", "red", "#FFF"].flatMap((hex) => [0, 0.25, 0.5, 1, 3, -1].map((w) => ({ hex, warmth: w, out: R.warmColor(hex, w) }))),
  };

  const settings = [
    null,
    {},
    { font: "comic", size: 99, lineHeight: 1.234, letterSpacing: 0.031, page: "sepia", ruler: "yes", follow: false, layout: "two" },
    { font: "dyslexic", size: 13.6, lineHeight: 9, letterSpacing: -1, align: "justify", margins: "wide", layout: "scroll", page: "night", warmth: "evening", highlight: "both", ruler: true, turn: "none", status: "none", follow: true, volumeKeys: true, extra: 1 },
    { size: 20.5, lineHeight: 1.75, letterSpacing: 0.05 },
  ].map((raw) => ({ raw, out: R.normalizeReaderSettings(raw) }));
  const spacing = [0, 0.02, 0.04, 0.06, 0.08, 0.1, 0.12, -1].map((letter) => ({ letter, word: R.wordSpacing(letter) }));
  const layouts = [];
  for (const [width, height] of [[320, 568], [360, 780], [412, 860], [600, 960], [820, 1180], [1180, 820], [1024, 768], [1366, 1024], [1440, 900], [2560, 1300], [90, 200]]) {
    for (const size of [14, 20, 30, 40]) {
      for (const margins of R.READER_OPTIONS.margins) {
        for (const layout of R.READER_OPTIONS.layout) {
          layouts.push([width, height, size, margins, layout, R.pageLayout({ width, height, size, margins, layout })]);
        }
      }
    }
  }

  const exported = starts.slice(1).map((items) => ({
    title: "A\nBook",
    author: "Someone",
    split: 26,
    items,
    out: R.annotationsMarkdown({ title: "A\nBook", author: "Someone" }, items, (a) => (a.wordStart < 26 ? "One" : "Two")),
  }));
  exported.push({ title: "", author: "", split: 0, items: [], out: R.annotationsMarkdown({ title: "" }, []) });

  return {
    generatedFrom: "packages/reader",
    note: "Generated by packages/reader/scripts/sync.js. Strings with emoji and controls are deliberate.",
    timelines, pages, durations, statuses, places, recaps, fold, search, snippets, colours, normalize: raws, merges, highlights, edits, deletions, bookmarks, reanchor: anchors, warmth,
    settings, spacing, layouts, exported,
    options: { readerDefaults: R.READER_DEFAULTS, readerOptions: R.READER_OPTIONS, pageColours: R.PAGE_COLOURS, highlights: R.HIGHLIGHTS },
  };
}
