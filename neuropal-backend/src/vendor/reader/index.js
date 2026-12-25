// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// NeuroPal reader core — the rules every client's reader shares.
//
// Spec: docs/READER-UX.md. Pure functions, no dependencies, no clock and no
// randomness of their own (callers pass `now` and ids), so the Dart and Swift
// ports can be checked against fixtures/cases.json case by case.
//
// POSITIONS. One integer says where you are in a document:
//   text documents  the word's index in the reader's word stream;
//   EPUB            chapter × 1 000 000 + the word's index in that chapter
//                   (chapter = spine index). This is what the server already
//                   stores in annotations.
// A TIMELINE lays all chapters end to end in words, so a position becomes an
// offset 0…total-1 for the page slider, the percentage and the time left.
//
// PAGES are stable: the printed page numbers when the document has them (PDF
// pages, an EPUB's page list), else one page per 250 words. They never change
// with the font size, the screen or the device. How many screens a page takes
// is the layout's business, not a page number.

import { FOLD_GROUPS } from "./fold-table.js";

export const STRIDE = 1000000;
export const WORDS_PER_PAGE = 250;
export const MAX_NOTE = 4000;
export const MAX_EXCERPT = 600;

// ---- small helpers ----------------------------------------------------------

const int = (v, d = 0) => (typeof v === "number" && Number.isFinite(v) ? Math.floor(v) : d);
const clamp = (n, lo, hi) => Math.min(hi, Math.max(lo, n));

// ---- positions ----------------------------------------------------------------

export function packPosition(chapter, word) {
  return Math.max(0, int(chapter)) * STRIDE + clamp(int(word), 0, STRIDE - 1);
}

export function unpackPosition(position) {
  const p = Math.max(0, int(position));
  return { chapter: Math.floor(p / STRIDE), word: p % STRIDE };
}

// ---- the timeline ---------------------------------------------------------------

/**
 * @param {{kind: "text"|"epub", chapters: {words: number}[]}} book
 * Every EPUB chapter counts for at least one word (a cover or a full-page
 * image is a place you can be).
 */
export function buildTimeline({ kind, chapters }) {
  const min = kind === "epub" ? 1 : 0;
  const lengths = (chapters || []).map((c) => Math.max(min, int(c && c.words)));
  const starts = [];
  let total = 0;
  for (const n of lengths) {
    starts.push(total);
    total += n;
  }
  return { kind: kind === "epub" ? "epub" : "text", lengths, starts, total };
}

/** Position → offset in the timeline (0 … total-1). */
export function offsetOf(t, position) {
  if (t.total <= 0) return 0;
  if (t.kind === "text") return clamp(int(position), 0, t.total - 1);
  const { chapter, word } = unpackPosition(position);
  if (chapter >= t.lengths.length) return t.total - 1;
  return t.starts[chapter] + Math.min(word, t.lengths[chapter] - 1);
}

/** The chapter an offset falls in (the last one that starts at or before it and isn't empty). */
export function chapterAtOffset(t, offset) {
  let lo = 0;
  let hi = t.starts.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (t.starts[mid] <= offset) lo = mid;
    else hi = mid - 1;
  }
  while (lo > 0 && t.lengths[lo] === 0) lo -= 1;
  return Math.max(0, lo);
}

export function positionAt(t, offset) {
  if (t.total <= 0) return 0;
  const o = clamp(int(offset), 0, t.total - 1);
  if (t.kind === "text") return o;
  const c = chapterAtOffset(t, o);
  return packPosition(c, o - t.starts[c]);
}

export function chapterOf(t, position) {
  return chapterAtOffset(t, offsetOf(t, position));
}

/** 0 at the first word, 1 at the last. */
export function fractionOf(t, position) {
  return t.total <= 1 ? 0 : offsetOf(t, position) / (t.total - 1);
}

export function positionAtFraction(t, fraction) {
  const f = clamp(typeof fraction === "number" && Number.isFinite(fraction) ? fraction : 0, 0, 1);
  return positionAt(t, Math.round(f * Math.max(0, t.total - 1)));
}

// ---- pages -----------------------------------------------------------------------

/**
 * @param anchors printed pages: [{ page: number|string, position: number }]
 *   (a PDF's pageMap in word positions, an EPUB's page list). Fewer than two
 *   usable ones → counted pages of 250 words.
 */
export function buildPages(t, { anchors = [], pageCount = 0 } = {}) {
  const real = [];
  const list = (Array.isArray(anchors) ? anchors : [])
    .filter((a) => a && (typeof a.page === "number" ? Number.isFinite(a.page) : typeof a.page === "string" && a.page.trim() !== ""))
    .map((a, i) => ({ label: String(a.page).trim(), offset: offsetOf(t, a.position), i }))
    .sort((a, b) => a.offset - b.offset || a.i - b.i);
  for (const a of list) {
    if (real.length && real[real.length - 1].label === a.label) continue;
    real.push({ label: a.label, offset: a.offset });
  }
  if (real.length >= 2 && t.total > 0) {
    const last = real[real.length - 1];
    const lastNumber = /^\d+$/.test(last.label) ? parseInt(last.label, 10) : 0;
    const count = Math.max(int(pageCount), lastNumber);
    return { real: true, anchors: real, count: count || real.length, last: count ? String(count) : last.label };
  }
  const count = Math.max(1, Math.ceil(t.total / WORDS_PER_PAGE));
  return { real: false, anchors: [], count, last: String(count) };
}

function anchorIndexAt(pages, offset) {
  let lo = 0;
  let hi = pages.anchors.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (pages.anchors[mid].offset <= offset) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

/** The label of the page a position is on: "12", "xiv". */
export function pageLabelAt(t, pages, position) {
  const o = offsetOf(t, position);
  if (pages.real) return pages.anchors[anchorIndexAt(pages, o)].label;
  return String(clamp(Math.floor(o / WORDS_PER_PAGE) + 1, 1, pages.count));
}

/** "Page 12 of 210" */
export function pageText(t, pages, position) {
  return `Page ${pageLabelAt(t, pages, position)} of ${pages.last}`;
}

/** Where a page starts, for "Go to page". Accepts what a person types; null when there's no such page. */
export function positionOfPage(t, pages, label) {
  const want = String(label ?? "").trim();
  if (!want || t.total <= 0) return null;
  if (pages.real) {
    const exact = pages.anchors.find((a) => a.label.toLowerCase() === want.toLowerCase());
    if (exact) return positionAt(t, exact.offset);
    if (!/^\d+$/.test(want)) return null;
    const n = parseInt(want, 10);
    if (n < 1 || n > pages.count) return null;
    // A page without text of its own (a full-page figure): the page before it.
    let hit = null;
    for (const a of pages.anchors) {
      if (/^\d+$/.test(a.label) && parseInt(a.label, 10) <= n) hit = a;
    }
    return positionAt(t, (hit || pages.anchors[0]).offset);
  }
  if (!/^\d+$/.test(want)) return null;
  const n = parseInt(want, 10);
  if (n < 1 || n > pages.count) return null;
  return positionAt(t, (n - 1) * WORDS_PER_PAGE);
}

// ---- time left ---------------------------------------------------------------------

export function wordsLeftInChapter(t, position) {
  if (t.total <= 0) return 0;
  const o = offsetOf(t, position);
  const c = chapterAtOffset(t, o);
  return Math.max(0, t.starts[c] + t.lengths[c] - o - 1);
}

export function wordsLeftInBook(t, position) {
  return t.total <= 0 ? 0 : Math.max(0, t.total - offsetOf(t, position) - 1);
}

/** "<1 min", "12 min", "1 h 5 min", "14 h" */
export function durationText(words, wpm) {
  const minutes = Math.max(0, words) / Math.max(40, typeof wpm === "number" && Number.isFinite(wpm) ? wpm : 180);
  if (minutes < 1) return "<1 min";
  const m = Math.round(minutes);
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  if (h >= 10 || rest === 0) return `${rest >= 30 && h >= 10 ? h + 1 : h} h`;
  return `${h} h ${rest} min`;
}

/** What the status line can show. */
export const STATUS_MODES = ["page", "chapter", "book", "percent", "none"];

/** The one line under the page. Tapping it goes to the next mode (see nextStatus). */
export function statusText(t, pages, position, wpm, mode = "page") {
  if (mode === "none" || t.total <= 0) return "";
  if (mode === "chapter") return `${durationText(wordsLeftInChapter(t, position), wpm)} left in chapter`;
  if (mode === "book") return `${durationText(wordsLeftInBook(t, position), wpm)} left in book`;
  if (mode === "percent") return `${percentOf(t, position)}%`;
  return pageText(t, pages, position);
}

export function nextStatus(mode) {
  return STATUS_MODES[(STATUS_MODES.indexOf(mode) + 1) % STATUS_MODES.length];
}

/** 0…100. Only the last word is 100, only the first page is 0. */
export function percentOf(t, position) {
  const f = fractionOf(t, position);
  if (f >= 1) return 100;
  return Math.min(99, Math.floor(f * 100 + 1e-9));
}

// ---- picking up where you left off -------------------------------------------------

const HOUR = 3600000;

/**
 * Two known places in one document (this device's and the server's): the
 * later one wins. { position, at: ISO }. Either may be null.
 */
export function newerPlace(a, b) {
  if (!a || !ISO.test(a.at)) return b && ISO.test(b.at) ? b : a || b || null;
  if (!b || !ISO.test(b.at)) return a;
  if (a.at !== b.at) return a.at > b.at ? a : b;
  return a.position >= b.position ? a : b;
}

/** Offer "Catch me up": away for 20 hours or more, and somewhere in the middle (5–98 %). */
export function offerRecap({ lastReadAt, now, fraction }) {
  if (!ISO.test(lastReadAt) || !ISO.test(now)) return false;
  return Date.parse(now) - Date.parse(lastReadAt) >= 20 * HOUR && fraction >= 0.05 && fraction < 0.98;
}

// ---- text folding (search and re-anchoring) --------------------------------------------

/** Accented letter → plain letters, built once from the grouped table. */
export const FOLD_TABLE = (() => {
  const table = new Map();
  for (const base of Object.keys(FOLD_GROUPS)) for (const ch of FOLD_GROUPS[base]) table.set(ch, base);
  return table;
})();

/** Lower case, accents and ligatures undone, combining marks and soft hyphens dropped, curly quotes and dashes made plain. */
export function foldText(s) {
  let out = "";
  for (const ch of String(s ?? "")) {
    const c = ch.codePointAt(0);
    if (c < 0x80) {
      out += c >= 0x41 && c <= 0x5a ? String.fromCharCode(c + 32) : ch;
      continue;
    }
    const mapped = FOLD_TABLE.get(ch);
    if (mapped !== undefined) {
      out += mapped;
      continue;
    }
    if ((c >= 0x0300 && c <= 0x036f) || c === 0x00ad || (c >= 0x200b && c <= 0x200d) || c === 0xfeff) continue;
    if (c === 0x2018 || c === 0x2019 || c === 0x02bc) out += "'";
    else if (c === 0x201c || c === 0x201d) out += '"';
    else if (c >= 0x2010 && c <= 0x2015) out += "-";
    else if ((c >= 0x391 && c <= 0x3a9) || (c >= 0x410 && c <= 0x42f)) out += String.fromCharCode(c + 32);
    else out += ch;
  }
  return out;
}

// Punctuation a word can carry at its ends. Written out (no \p{…}): older
// JavaScript engines don't have it, and every port must agree on the list.
const PUNCTUATION = [
  [0x21, 0x2f], [0x3a, 0x40], [0x5b, 0x60], [0x7b, 0x7e], [0xa1, 0xa1], [0xa7, 0xa7], [0xab, 0xab], [0xb6, 0xb7], [0xbb, 0xbb], [0xbf, 0xbf],
  [0x2010, 0x2027], [0x2030, 0x205e], [0x3001, 0x3003], [0x3008, 0x3011], [0x3014, 0x301f],
  [0xff01, 0xff0f], [0xff1a, 0xff20], [0xff3b, 0xff40], [0xff5b, 0xff65],
];

/** @param c a UTF-16 code unit (every range above is one unit long) */
export function isPunctuation(c) {
  for (const [from, to] of PUNCTUATION) {
    if (c < from) return false;
    if (c <= to) return true;
  }
  return false;
}

/** A word as search compares it: folded, without punctuation at its ends ("(Schrödinger’s," → "schrodinger's"). */
export function searchWord(word) {
  const f = foldText(word);
  let a = 0;
  let b = f.length;
  while (a < b && isPunctuation(f.charCodeAt(a))) a += 1;
  while (b > a && isPunctuation(f.charCodeAt(b - 1))) b -= 1;
  return f.slice(a, b);
}

export function searchIndex(words) {
  return words.map(searchWord);
}

/** What the person typed → comparable words. */
export function searchQuery(query) {
  return String(query ?? "")
    .slice(0, 200)
    .split(/\s+/)
    .map(searchWord)
    .filter(Boolean);
}

/**
 * Where a query occurs in a word stream. One word matches inside words
 * ("photon" finds "biphotons"); several match in order, the first may end a
 * word and the last may start one ("tangled pho" finds "entangled photons").
 * Words that are only punctuation (a dash, an equals sign) are read over.
 * @returns {{start:number,end:number}[]} word ranges, both ends included
 */
export function searchWords(index, query, limit = 200) {
  const q = Array.isArray(query) ? query : searchQuery(query);
  const hits = [];
  if (!q.length) return hits;
  const last = q.length - 1;
  for (let i = 0; i < index.length && hits.length < limit; i++) {
    const w = index[i];
    if (w === "") continue;
    if (last === 0) {
      if (w.includes(q[0])) hits.push({ start: i, end: i });
      continue;
    }
    if (!w.endsWith(q[0])) continue;
    let j = i;
    let k = 1;
    for (; k <= last; k++) {
      do j += 1;
      while (j < index.length && index[j] === "");
      if (j >= index.length || !(k === last ? index[j].startsWith(q[k]) : index[j] === q[k])) break;
    }
    if (k > last) {
      hits.push({ start: i, end: j });
      i = j;
    }
  }
  return hits;
}

/** The words around a hit: { before, match, after }. */
export function snippet(words, start, end, radius = 8) {
  const s = clamp(int(start), 0, Math.max(0, words.length - 1));
  const e = clamp(int(end), s, Math.max(0, words.length - 1));
  const from = Math.max(0, s - radius);
  const to = Math.min(words.length, e + 1 + radius);
  return {
    before: (from > 0 ? "… " : "") + words.slice(from, s).join(" "),
    match: words.slice(s, e + 1).join(" "),
    after: words.slice(e + 1, to).join(" ") + (to < words.length ? " …" : ""),
  };
}

// ---- bookmarks, highlights, notes --------------------------------------------------------

/**
 * Four highlight colours. The name is stored; each client draws the fill for
 * its page (light or dark) and the underline style, so the four can be told
 * apart without seeing colour.
 */
export const HIGHLIGHTS = [
  { name: "yellow", label: "Yellow", light: "#FFE58F", dark: "#5C4B0E", underline: "solid", ink: "#8A6A00", inkDark: "#FFD84D" },
  { name: "green", label: "Green", light: "#BFE9BE", dark: "#1E4F2D", underline: "dotted", ink: "#1F6B33", inkDark: "#7DDC92" },
  { name: "blue", label: "Blue", light: "#C2DEFF", dark: "#1D4270", underline: "dashed", ink: "#1B5EA8", inkDark: "#8CC2FF" },
  { name: "pink", label: "Pink", light: "#FFCBDD", dark: "#5E2743", underline: "double", ink: "#A3285F", inkDark: "#FF9CC4" },
];
const HIGHLIGHT_NAMES = HIGHLIGHTS.map((h) => h.name);

/** A stored colour → one of the four names. Older apps stored a hex value: the nearest hue wins. */
export function highlightName(value) {
  const v = String(value ?? "").trim().toLowerCase();
  if (HIGHLIGHT_NAMES.includes(v)) return v;
  const m = /^#?([0-9a-f]{6})$/.exec(v);
  if (!m) return "yellow";
  const n = parseInt(m[1], 16);
  const r = (n >> 16) / 255;
  const g = ((n >> 8) & 255) / 255;
  const b = (n & 255) / 255;
  const max = Math.max(r, g, b);
  const d = max - Math.min(r, g, b);
  if (d < 0.04) return "yellow";
  let h;
  if (max === r) h = ((g - b) / d + 6) % 6;
  else if (max === g) h = (b - r) / d + 2;
  else h = (r - g) / d + 4;
  h *= 60;
  if (h < 20 || h >= 290) return "pink";
  if (h < 75) return "yellow";
  if (h < 170) return "green";
  return "blue";
}

const ID = /^[A-Za-z0-9_-]{1,64}$/;
const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/;
const cleanText = (s, max) =>
  typeof s === "string"
    ? s
        // eslint-disable-next-line no-control-regex
        .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
        .trim()
        .slice(0, max)
        // never half a character (an emoji cut in two)
        .replace(/[\ud800-\udbff]$/, "")
    : "";

/**
 * One annotation as every client and the server keep it, or null.
 *   { id, kind: "highlight"|"bookmark", wordStart, wordEnd, color, excerpt,
 *     note, page, createdAt, updatedAt, deletedAt }
 * wordStart/wordEnd are positions, both included. A deleted one keeps only
 * its id, kind and stamps: no text of it is left behind.
 */
export function normalizeAnnotation(raw) {
  if (!raw || typeof raw !== "object") return null;
  const id = String(raw.id ?? "");
  if (!ID.test(id)) return null;
  const kind = raw.kind === "bookmark" ? "bookmark" : raw.kind === "highlight" ? "highlight" : null;
  if (!kind) return null;
  const createdAt = ISO.test(raw.createdAt) ? raw.createdAt : null;
  const updatedAt = ISO.test(raw.updatedAt) ? raw.updatedAt : createdAt;
  if (!updatedAt) return null;
  const deletedAt = ISO.test(raw.deletedAt) ? raw.deletedAt : null;
  if (deletedAt) {
    return { id, kind, wordStart: 0, wordEnd: 0, color: null, excerpt: "", note: "", page: null, createdAt: createdAt || updatedAt, updatedAt, deletedAt };
  }
  const valid = (v) => typeof v === "number" && Number.isSafeInteger(v) && v >= 0;
  if (!valid(raw.wordStart)) return null;
  const wordEnd = kind === "bookmark" ? raw.wordStart : valid(raw.wordEnd) ? Math.max(raw.wordStart, raw.wordEnd) : raw.wordStart;
  const page = typeof raw.page === "number" && Number.isFinite(raw.page) ? String(int(raw.page)) : cleanText(raw.page, 20);
  return {
    id,
    kind,
    wordStart: raw.wordStart,
    wordEnd,
    color: kind === "highlight" ? highlightName(raw.color) : null,
    excerpt: cleanText(raw.excerpt, MAX_EXCERPT),
    note: kind === "highlight" ? cleanText(raw.note, MAX_NOTE) : "",
    page: page || null,
    createdAt: createdAt || updatedAt,
    updatedAt,
    deletedAt: null,
  };
}

const stampOf = (a) => (a.deletedAt && a.deletedAt > a.updatedAt ? a.deletedAt : a.updatedAt);

// A fixed order between two different copies with the same stamp: the first
// field that differs decides. Text compares by UTF-16 code unit (what < does
// here; the Swift port has to ask for it).
function compareContent(a, b) {
  for (const key of ["kind", "wordStart", "wordEnd", "color", "excerpt", "note", "page", "createdAt"]) {
    const x = a[key] ?? "";
    const y = b[key] ?? "";
    if (x !== y) return x > y ? 1 : -1;
  }
  return 0;
}

/** Which copy of one annotation wins: the later change; at the same moment a deletion, then a fixed order. */
export function newerAnnotation(a, b) {
  const sa = stampOf(a);
  const sb = stampOf(b);
  if (sa !== sb) return sa > sb ? a : b;
  if (!!a.deletedAt !== !!b.deletedAt) return a.deletedAt ? a : b;
  return compareContent(a, b) >= 0 ? a : b;
}

/** Union by id. The order of the arguments never changes the result. */
export function mergeAnnotations(a, b) {
  const byId = new Map();
  for (const raw of [...(a || []), ...(b || [])]) {
    const item = normalizeAnnotation(raw);
    if (!item) continue;
    const prev = byId.get(item.id);
    byId.set(item.id, prev ? newerAnnotation(prev, item) : item);
  }
  return sortAnnotations([...byId.values()]);
}

export function sortAnnotations(items) {
  return [...items].sort((a, b) => a.wordStart - b.wordStart || a.wordEnd - b.wordEnd || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

export const liveAnnotations = (items) => (items || []).filter((a) => !a.deletedAt);

/** A change stamp that beats the one it replaces, whatever this device's clock says. */
export function laterStamp(now, previous) {
  if (!previous || now > previous) return now;
  return new Date(Date.parse(previous) + 1).toISOString();
}

function tombstone(a, now) {
  const at = laterStamp(now, stampOf(a));
  return { ...a, wordStart: 0, wordEnd: 0, color: null, excerpt: "", note: "", page: null, updatedAt: at, deletedAt: at };
}

const sameChapter = (a, b) => Math.floor(a / STRIDE) === Math.floor(b / STRIDE);

/**
 * Highlight a range. Highlights never overlap: highlighting over existing
 * ones joins them into one, in the new colour, and keeps their notes.
 * @param excerptOf (start, end) => the words of a range, for the joined one
 */
export function addHighlight(items, { id, wordStart, wordEnd, color, note = "", page = null }, now, excerptOf) {
  let start = Math.min(wordStart, wordEnd);
  let end = Math.max(wordStart, wordEnd);
  const touched = [];
  // Growing over one highlight can reach the next: repeat until stable.
  for (let grew = true; grew; ) {
    grew = false;
    for (const a of items) {
      if (a.deletedAt || a.kind !== "highlight" || touched.includes(a) || !sameChapter(a.wordStart, start)) continue;
      if (a.wordStart > end || a.wordEnd < start) continue;
      touched.push(a);
      if (a.wordStart < start || a.wordEnd > end) grew = true;
      start = Math.min(start, a.wordStart);
      end = Math.max(end, a.wordEnd);
    }
  }
  const notes = sortAnnotations(touched).map((a) => a.note).filter(Boolean);
  if (note) notes.push(note);
  const keep = touched.length ? [...touched].sort((a, b) => (a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : a.id < b.id ? -1 : 1))[0] : null;
  const joined = normalizeAnnotation({
    id: keep ? keep.id : id,
    kind: "highlight",
    wordStart: start,
    wordEnd: end,
    color,
    excerpt: excerptOf(start, end),
    note: [...new Set(notes)].join("\n\n"),
    page: keep && keep.wordStart === start ? (keep.page ?? page) : page,
    createdAt: keep ? keep.createdAt : now,
    updatedAt: keep ? laterStamp(now, stampOf(keep)) : now,
  });
  const next = items.filter((a) => a !== keep).map((a) => (touched.includes(a) ? tombstone(a, now) : a));
  next.push(joined);
  return { items: sortAnnotations(next), id: joined.id };
}

/** Change a highlight's colour or note. */
export function editAnnotation(items, id, patch, now) {
  return sortAnnotations(
    items.map((a) =>
      a.id === id && !a.deletedAt
        ? normalizeAnnotation({
            ...a,
            ...(patch.color !== undefined ? { color: patch.color } : {}),
            ...(patch.note !== undefined ? { note: patch.note } : {}),
            updatedAt: laterStamp(now, stampOf(a)),
          })
        : a,
    ),
  );
}

export function deleteAnnotation(items, id, now) {
  return items.map((a) => (a.id === id && !a.deletedAt ? tombstone(a, now) : a));
}

/** The bookmarks on what is in view (positions, both ends included). */
export function bookmarksIn(items, start, end) {
  return liveAnnotations(items).filter((a) => a.kind === "bookmark" && a.wordStart >= start && a.wordStart <= end);
}

/** Bookmark the page in view, or take its bookmarks off. */
export function toggleBookmark(items, { id, start, end, excerpt = "", page = null }, now) {
  const on = bookmarksIn(items, start, end);
  if (on.length) return { items: items.map((a) => (on.includes(a) ? tombstone(a, now) : a)), added: false };
  const added = normalizeAnnotation({ id, kind: "bookmark", wordStart: start, wordEnd: start, excerpt, page, createdAt: now, updatedAt: now });
  return { items: sortAnnotations([...items, added]), added: true };
}

/**
 * Where a highlight is now. Word numbers can shift when a document is
 * processed again, so its words are checked and, if they moved, looked for:
 * the nearest place that matches wins. Null = its words are gone.
 * @param words the chapter's words (EPUB) or the document's (text)
 * @param start,end word indexes in that list, both included
 */
export function reanchor(words, { start, end, excerpt }) {
  const want = String(excerpt ?? "").split(/\s+/).map(searchWord).filter(Boolean).slice(0, 12);
  const inside = start >= 0 && start < words.length;
  if (!want.length) return inside ? { start, end: Math.min(end, words.length - 1), moved: false } : null;
  const matchesAt = (i) => {
    let k = 0;
    let j = i;
    for (; j < words.length && k < want.length; j++) {
      const w = searchWord(words[j]);
      if (!w) continue;
      if (w !== want[k]) return false;
      k += 1;
    }
    return k === want.length;
  };
  const startsWord = (i) => i >= 0 && i < words.length && searchWord(words[i]) === want[0];
  if (inside && matchesAt(start)) return { start, end: Math.min(end, words.length - 1), moved: false };
  // From the nearest word there is (the document may have become shorter).
  const from = clamp(start, 0, words.length - 1);
  for (let d = 0; from - d >= 0 || from + d < words.length; d++) {
    for (const i of [from - d, from + d]) {
      if (startsWord(i) && matchesAt(i)) return { start: i, end: Math.min(i + (end - start), words.length - 1), moved: true };
    }
  }
  return null;
}

// ---- night warmth ----------------------------------------------------------------------

/**
 * How warm the page is at a time of day, 0…1 (minutes since midnight, local):
 * nothing until 18:30, full from 22:00 to 05:30, gone by 07:30.
 */
export function nightWarmth(minutes) {
  const m = ((int(minutes) % 1440) + 1440) % 1440;
  if (m >= 1320 || m < 330) return 1;
  if (m >= 1110) return (m - 1110) / 210;
  if (m < 450) return (450 - m) / 120;
  return 0;
}

/** A page or text colour with the blue taken down. Both change together, so the contrast holds. */
export function warmColor(hex, warmth) {
  const m = /^#([0-9a-f]{6})$/i.exec(String(hex));
  if (!m) return hex;
  const w = clamp(typeof warmth === "number" && Number.isFinite(warmth) ? warmth : 0, 0, 1);
  const n = parseInt(m[1], 16);
  const ch = (v, f) => Math.round(v * f).toString(16).padStart(2, "0");
  return `#${ch(n >> 16, 1)}${ch((n >> 8) & 255, 1 - 0.09 * w)}${ch(n & 255, 1 - 0.3 * w)}`.toUpperCase();
}

// ---- how the page looks ------------------------------------------------------------------

/**
 * Page colours. "theme" is the skin's own surface. The others come from the
 * design tokens (Classic light and sepia, Signal's warm base, Classic dark's
 * lowest surface), so text on them already reads at AA or better.
 */
export const PAGE_COLOURS = [
  { name: "theme", label: "Match the skin", dark: null, background: null, text: null, dim: null },
  { name: "paper", label: "Paper", dark: false, background: "#FAFAF7", text: "#1A1A1A", dim: "#505058" },
  { name: "sepia", label: "Sepia", dark: false, background: "#F3EBDD", text: "#2A2418", dim: "#5A4E35" },
  { name: "dusk", label: "Dusk", dark: true, background: "#1A1614", text: "#F4EEE9", dim: "#CFC5BD" },
  { name: "night", label: "Night", dark: true, background: "#0E0E0E", text: "#E4E2E1", dim: "#D0C6C8" },
];

/** What the display options offer. The first value of a list is its default unless READER_DEFAULTS says otherwise. */
export const READER_OPTIONS = {
  // "book" is the publisher's own type (EPUB only; elsewhere it reads as "skin").
  font: ["skin", "book", "atkinson", "inter", "serif", "mono", "dyslexic"],
  size: { min: 14, max: 40, step: 1 },
  lineHeight: { min: 1.2, max: 2.4, step: 0.1 },
  // em; the space between words grows with it (wordSpacing)
  letterSpacing: { min: 0, max: 0.12, step: 0.02 },
  align: ["left", "justify"],
  margins: ["normal", "narrow", "wide"],
  layout: ["auto", "one", "two", "scroll"],
  page: PAGE_COLOURS.map((c) => c.name),
  warmth: ["off", "evening", "always"],
  highlight: ["word", "sentence", "both", "none"],
  turn: ["slide", "fade", "none"],
  status: STATUS_MODES,
};

export const READER_DEFAULTS = {
  font: "skin",
  size: 20,
  lineHeight: 1.6,
  letterSpacing: 0,
  align: "left",
  margins: "normal",
  layout: "auto",
  page: "theme",
  warmth: "off",
  highlight: "word",
  ruler: false,
  turn: "slide",
  status: "page",
  /** Turn the pages with the voice. */
  follow: true,
  /** Android: the volume keys turn pages while nothing is being read aloud. */
  volumeKeys: false,
};

const stepped = (v, { min, max, step }, d) => {
  if (typeof v !== "number" || !Number.isFinite(v)) return d;
  return Math.round(clamp(Math.round(v / step) * step, min, max) * 100) / 100;
};

/** Whatever was stored (or an older app's values under these names) → complete, valid settings. */
export function normalizeReaderSettings(raw) {
  const o = raw && typeof raw === "object" ? raw : {};
  const pick = (key) => (READER_OPTIONS[key].includes(o[key]) ? o[key] : READER_DEFAULTS[key]);
  const flag = (key) => (typeof o[key] === "boolean" ? o[key] : READER_DEFAULTS[key]);
  return {
    font: pick("font"),
    size: stepped(o.size, READER_OPTIONS.size, READER_DEFAULTS.size),
    lineHeight: stepped(o.lineHeight, READER_OPTIONS.lineHeight, READER_DEFAULTS.lineHeight),
    letterSpacing: stepped(o.letterSpacing, READER_OPTIONS.letterSpacing, READER_DEFAULTS.letterSpacing),
    align: pick("align"),
    margins: pick("margins"),
    layout: pick("layout"),
    page: pick("page"),
    warmth: pick("warmth"),
    highlight: pick("highlight"),
    ruler: flag("ruler"),
    turn: pick("turn"),
    status: pick("status"),
    follow: flag("follow"),
    volumeKeys: flag("volumeKeys"),
  };
}

/** Space between words for a letter spacing (both in em): 0.12 letters → 0.16 words, WCAG 1.4.12's pair. */
export function wordSpacing(letterSpacing) {
  return Math.round(Math.max(0, letterSpacing) * (4 / 3) * 1000) / 1000;
}

/** How warm the page is now, for a warmth setting and the local time of day in minutes. */
export function pageWarmth(setting, minutes) {
  if (setting === "always") return 1;
  return setting === "evening" ? nightWarmth(minutes) : 0;
}

const SIDE = { narrow: { share: 0.04, min: 16, measure: 40 }, normal: { share: 0.065, min: 24, measure: 34 }, wide: { share: 0.1, min: 36, measure: 27 } };

/**
 * Columns and margins for a page area (px, pt, dp), the same rule on every
 * screen: lines of at most 34 em (about 68 letters; 40 with narrow margins,
 * 27 with wide ones), two columns when the screen is wide and each column
 * still holds 21 em.
 * @returns {{ scroll: boolean, columns: 1|2, columnWidth: number, gap: number, margin: number }}
 *   margin = the space left and right of the text
 */
export function pageLayout({ width, height, size, margins = "normal", layout = "auto" }) {
  const side = SIDE[margins] || SIDE.normal;
  const w = Math.max(120, int(width));
  const min = Math.min(Math.max(side.min, Math.round(w * side.share)), Math.floor(w * 0.2));
  const scroll = layout === "scroll";
  const gap = Math.max(40, Math.round(size * 2.4));
  const measure = Math.round(size * side.measure);
  const half = Math.floor((w - 2 * min - gap) / 2);
  const wide = layout === "two" ? half >= size * 12 : layout === "auto" && w > height && w >= 840 && half >= size * 21;
  const columns = !scroll && wide ? 2 : 1;
  const room = columns === 2 ? half : w - 2 * min;
  const columnWidth = Math.min(room, measure);
  const used = columns * columnWidth + (columns - 1) * gap;
  return { scroll, columns, columnWidth, gap, margin: Math.floor((w - used) / 2) };
}

// ---- notes, taken out ----------------------------------------------------------------------

/**
 * Highlights, notes and bookmarks as Markdown, in reading order.
 * @param chapterOfItem (annotation) => chapter title or ""
 */
export function annotationsMarkdown({ title, author = "" }, items, chapterOfItem = () => "") {
  const oneLine = (s) => String(s ?? "").replace(/\s+/g, " ").trim();
  const lines = [`# ${oneLine(title) || "Untitled"}`];
  if (oneLine(author)) lines.push("", oneLine(author));
  let chapter = null;
  for (const a of sortAnnotations(liveAnnotations(items))) {
    const c = oneLine(chapterOfItem(a));
    if (c !== chapter) {
      chapter = c;
      if (c) lines.push("", `## ${c}`);
    }
    const page = a.page ? ` (page ${a.page})` : "";
    if (a.kind === "bookmark") {
      lines.push("", `- Bookmark${page}${a.excerpt ? `: ${oneLine(a.excerpt)}` : ""}`);
      continue;
    }
    lines.push("", `> ${oneLine(a.excerpt)}`, "", `${HIGHLIGHTS.find((h) => h.name === a.color).label}${page}`);
    if (a.note) lines.push("", ...a.note.split("\n"));
  }
  return `${lines.join("\n")}\n`;
}
