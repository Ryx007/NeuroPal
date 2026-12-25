// A document as the reader uses it: chapters for the reading page, words for the
// voice, contents, pages, search. Two kinds behind one shape:
//   TextBook   PDF, arXiv, Word, Markdown, plain text: all words are here at once
//   EpubBook   the publisher's own chapters; their words are counted by the page
//              that shows them, or in plain code for a chapter nobody looks at
//
// Both have: kind, title, author, lang, rtl, parts (how many chapters the page is
// given), timeline, pages, contents, hasChapters, and
//   locate(position) → { part, word }      position(part, word) → position
//   chapterTitle(position)                 chapter(part) → the page's command
//   stream(position) → words for the voice, or null when not counted yet
//   loadStream(position)                   the same, however long it takes
//   sayEquations(how)                      "off" | "placeholder" | "aloud"
//   excerpt(start, end)                    search(query, signal)      find(excerpt)
import {
  buildPages,
  buildTimeline,
  packPosition,
  pageLabelAt,
  searchQuery,
  searchWord,
  searchWords,
  snippet,
  unpackPosition,
} from "../reader-core/index";
import { chapterTokens } from "../reader-core/epub-words";
import { chapterAt, chapterLengths, detectLanguage, partAt, partBlocks, sentenceEnds, shapeText } from "../reader-core/text";
import { chapterBase, getBookText, searchBook, ticketFor } from "../services/network";
import { getApiStatus } from "../store/ApiLink";
import { latexToSpeech } from "../utils/mathSpeech";
import { withSavedFiles } from "./bookFiles";
import { readBookFile, savedDocument } from "./offline";

const isRtl = (lang) => /^(ar|he|fa|ur|yi)\b/i.test(lang);
const authorOf = (doc, own) => (doc.meta?.authors?.length ? doc.meta.authors : own || []).join(", ");
const breathe = () => new Promise((r) => setTimeout(r, 0));
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

/** Three stretches of a quotation to look for: its start, its middle, and a shorter start (a source can be cut mid-word). */
function probes(excerpt) {
  const q = searchQuery(String(excerpt).slice(0, 600).replace(/…/g, " ")).slice(0, 60);
  if (q.length < 3) return q.length ? [q] : [];
  const mid = Math.floor(q.length / 2);
  return [q.slice(0, 9), q.slice(mid, mid + 7), q.slice(1, 6)].filter((p) => p.length >= 3);
}

// ---- text ------------------------------------------------------------------------

export class TextBook {
  constructor(doc, data, equations) {
    const d = shapeText(data);
    this.kind = "text";
    this.doc = d;
    this.title = doc.title;
    this.author = authorOf(doc);
    this.lang = detectLanguage(d.words) ?? "en";
    this.rtl = isRtl(this.lang);
    this.parts = d.parts.length;
    this.timeline = buildTimeline({ kind: "text", chapters: chapterLengths(d) });
    this.pages = buildPages(this.timeline, { anchors: d.anchors, pageCount: data.pageCount });
    this.hasChapters = d.chapters.length > 1;
    this.contents = d.chapters.map((c) => ({ title: c.title, depth: 0, position: c.start, page: pageLabelAt(this.timeline, this.pages, c.start) }));
    this.all = { words: d.words, speech: d.speech, paraOf: d.paraOf, sentenceEnd: d.ends, start: 0 };
    this.empty = d.words.length === 0;
    this.hasEquations = d.equations.length > 0;
    if (equations !== "placeholder") this.sayEquations(equations);
  }

  sayEquations(how) {
    const speech = [...this.all.speech];
    for (const e of this.doc.equations) speech[e.word] = how === "off" ? "" : (how === "aloud" && e.tex && latexToSpeech(e.tex)) || "equation";
    this.all = { ...this.all, speech };
  }

  locate(position) {
    const part = partAt(this.doc, position);
    return { part, word: Math.max(0, position - this.doc.parts[part].start) };
  }
  position(part, word) {
    return (this.doc.parts[part]?.start ?? 0) + word;
  }
  chapterTitle(position) {
    const c = chapterAt(this.doc, position);
    return c >= 0 ? this.doc.chapters[c].title : "";
  }
  async chapter(part) {
    return { type: "chapter", index: part, kind: "text", title: this.chapterTitle(this.doc.parts[part].start) || this.title, lang: this.lang, blocks: partBlocks(this.doc, part) };
  }
  stream() {
    return this.all;
  }
  async loadStream() {
    return this.all;
  }
  excerpt(start, end) {
    return this.doc.words.slice(start, end + 1).join(" ");
  }

  /** Every word as search compares it, made in slices so that nothing waits for it. */
  index() {
    this.made ??= (async () => {
      const { words } = this.doc;
      const out = new Array(words.length);
      for (let i = 0; i < words.length; i++) {
        out[i] = searchWord(words[i]);
        if (i % 4000 === 3999) await breathe();
      }
      return out;
    })();
    return this.made;
  }
  async search(query, signal) {
    const index = await this.index();
    if (signal.aborted) return { hits: [], more: false };
    const found = searchWords(index, query, 201);
    return { hits: found.slice(0, 200).map((h) => ({ ...h, ...snippet(this.doc.words, h.start, h.end) })), more: found.length > 200 };
  }
  async find(excerpt) {
    const index = await this.index();
    for (const p of probes(excerpt)) {
      const [hit] = searchWords(index, p, 1);
      if (hit) return hit;
    }
    return null;
  }
}

// ---- EPUB ------------------------------------------------------------------------

const MAX_WORDS = 400000;
/** Pictures of one chapter that go in with it while there is a connection. */
const ROOM_ONLINE = 1.5 * 1024 * 1024;
const ROOM_ALONE = 24 * 1024 * 1024;

export class EpubBook {
  constructor(doc, id, manifest, equations) {
    this.kind = "epub";
    this.id = id;
    this.manifest = manifest;
    this.equations = equations;
    this.title = doc.title;
    this.author = authorOf(doc, manifest.meta?.authors);
    this.lang = String(manifest.meta?.language || "").toLowerCase().split(/[-_]/)[0] || "en";
    this.rtl = isRtl(this.lang);
    this.parts = manifest.spine.length;
    this.hrefs = new Map(manifest.spine.map((s, i) => [s.href, i]));
    this.timeline = buildTimeline({ kind: "epub", chapters: manifest.spine });
    const anchors = (manifest.pageList || []).filter((p) => p.chapter !== null).map((p) => ({ page: p.page, position: packPosition(p.chapter, p.word) }));
    this.pages = buildPages(this.timeline, { anchors });
    const at = (part, word = 0) => packPosition(part, word);
    const row = (title, depth, position) => ({ title, depth, position, page: position === null ? "" : pageLabelAt(this.timeline, this.pages, position) });
    this.contents = [];
    const walk = (nodes, depth) => {
      for (const n of nodes || []) {
        this.contents.push(row(n.title || "Untitled", Math.min(depth, 4), n.chapter === null || n.chapter === undefined ? null : at(n.chapter, n.word)));
        walk(n.children, depth + 1);
      }
    };
    walk(manifest.toc, 0);
    if (!this.contents.some((c) => c.position !== null) && this.parts > 1) {
      this.contents = manifest.spine.map((s, i) => row(s.title || `Section ${i + 1}`, 0, at(i)));
    }
    this.hasChapters = this.contents.length > 1;
    this.counted = new Map(); // part → { kinds, glue, quiet, byPage, stream }
    this.texts = new Map(); // part → Promise of its XHTML
  }

  locate(position) {
    const { chapter, word } = unpackPosition(position);
    return { part: Math.min(this.parts - 1, chapter), word };
  }
  position(part, word) {
    return packPosition(part, word);
  }
  chapterTitle(position) {
    let title = "";
    for (const c of this.contents) if (c.position !== null && c.position <= position) title = c.title;
    return title;
  }

  /** The chapter file: this phone's copy when there is one. */
  text(part) {
    const have = this.texts.get(part);
    if (have) return have;
    const { href } = this.manifest.spine[part];
    const p = (async () => (await readBookFile(await savedDocument(this.id), href)) ?? getBookText(this.id, href))();
    this.texts.set(part, p);
    p.catch(() => this.texts.delete(part));
    if (this.texts.size > 8) for (const k of [...this.texts.keys()]) if (Math.abs(k - part) > 3) this.texts.delete(k);
    return p;
  }

  async chapter(part) {
    const { href } = this.manifest.spine[part];
    const text = await this.text(part);
    const record = await savedDocument(this.id);
    const saved = Boolean(record?.files?.[href]);
    const up = getApiStatus().state;
    // What the book names comes from the server with this pass. A saved chapter
    // doesn't wait for a server that may not be there.
    const pass = ticketFor(this.id).catch(() => null);
    const ticket = saved ? (up === "down" ? null : await Promise.race([pass, wait(700).then(() => null)])) : await pass;
    return {
      type: "chapter",
      index: part,
      kind: "epub",
      xhtml: saved ? await withSavedFiles(record, href, text, up === "ok" && ticket !== null ? ROOM_ONLINE : ROOM_ALONE) : text,
      base: chapterBase(this.id, href, ticket),
      lang: this.lang,
      title: this.chapterTitle(packPosition(part, 0)) || `Section ${part + 1}`,
    };
  }

  /** What the page counted: { words, kinds, pids, glue }. It knows best. */
  learn(part, t) {
    if (this.counted.get(part)?.byPage || !Array.isArray(t.words) || t.words.length > MAX_WORDS || t.kinds?.length !== t.words.length || t.pids?.length !== t.words.length) return;
    this.count(part, { ...t, words: t.words.map((w) => String(w).slice(0, 200)), quiet: [] }, true);
  }
  /** Hidden text and the numbers of notes: counted, not spoken. */
  hush(part, ranges) {
    const c = this.counted.get(part);
    if (!c || !Array.isArray(ranges)) return;
    c.quiet = ranges;
    this.voice(c);
  }

  count(part, { words, kinds, pids, glue, quiet }, byPage) {
    const paraOf = Int32Array.from(pids, (p) => Number(p) || 0);
    const c = {
      kinds,
      quiet,
      byPage,
      glue: [...(glue || [])].sort((a, b) => b - a), // last first
      stream: { words, speech: words, paraOf, sentenceEnd: sentenceEnds(words, paraOf, (i) => kinds[i] !== "w"), start: packPosition(part, 0) },
    };
    this.counted.set(part, c);
    this.voice(c);
  }

  /** What is said for each word of a chapter. */
  voice(c) {
    const equation = this.equations === "off" ? "" : "equation";
    const speech = c.stream.words.map((w, i) => (c.kinds[i] === "w" ? w : c.kinds[i] === "eq" ? equation : ""));
    for (const [from, to] of c.quiet) speech.fill("", from, to + 1);
    // "un" + "likely" are two words to count and one to say.
    for (const i of c.glue) {
      if (i <= 0 || i >= speech.length) continue;
      speech[i - 1] += speech[i];
      speech[i] = "";
    }
    c.stream = { ...c.stream, speech };
  }
  sayEquations(how) {
    this.equations = how;
    for (const c of this.counted.values()) this.voice(c);
  }

  stream(position) {
    return this.counted.get(this.locate(position).part)?.stream ?? null;
  }
  async loadStream(position) {
    const { part } = this.locate(position);
    if (!this.counted.has(part)) {
      const text = await this.text(part);
      if (!this.counted.has(part)) this.count(part, chapterTokens(text), false);
    }
    return this.counted.get(part).stream;
  }

  excerpt(start, end) {
    const s = this.stream(start);
    if (!s) return "";
    return s.words
      .slice(start - s.start, end - s.start + 1)
      .filter((w) => w !== "[image]" && w !== "[equation]")
      .join(" ");
  }

  async search(query, signal) {
    const r = await searchBook(this.id, query, signal);
    return {
      hits: r.hits.map((h) => ({ start: packPosition(h.chapter, h.start), end: packPosition(h.chapter, h.end), before: h.before, match: h.match, after: h.after })),
      more: r.more,
    };
  }
  async find(excerpt) {
    for (const p of probes(excerpt)) {
      const [h] = (await searchBook(this.id, p.join(" "))).hits;
      if (h) return { start: packPosition(h.chapter, h.start), end: packPosition(h.chapter, h.end) };
    }
    return null;
  }

  /** A link in the book → { part, anchor } in it, or null when it leads out of it. */
  resolve(href) {
    const [address, hash = ""] = String(href).split("#");
    const mark = `/documents/${encodeURIComponent(this.id)}/epub/`;
    const from = address.indexOf(mark);
    if (from < 0) return null;
    const decode = (s) => {
      try {
        return decodeURIComponent(s);
      } catch {
        return s;
      }
    };
    const path = address
      .slice(from + mark.length)
      .split("?")[0]
      .replace(/^t\/[^/]+\//, "")
      .split("/")
      .map(decode)
      .join("/");
    const part = this.hrefs.get(path);
    return part === undefined ? null : { part, anchor: hash ? decode(hash) : null };
  }
}

/** The saved or fetched content → a book, or null when there is nothing to read in it. */
export function bookFrom(doc, id, { text, manifest }, equations) {
  if (manifest) return Array.isArray(manifest.spine) && manifest.spine.length ? new EpubBook(doc, id, manifest, equations) : null;
  if (!text) return null;
  const book = new TextBook(doc, text, equations);
  return book.empty ? null : book;
}
