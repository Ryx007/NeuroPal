// A document as the reader uses it: chapters for the reading page, words for
// the voice, contents, pages, search. Two kinds behind one shape:
//   text   PDF, arXiv, Word, Markdown, plain text: all words are here at once
//   epub   the publisher's own chapters; their words are counted by the page
//          that shows them (or by a hidden one, for a chapter nobody looks at)
import { chapterDocument, randomNonce } from "@/lib/reader-core/page/chapter.js";
import { FRAME_SOURCE } from "@/lib/reader-core/page/frame-source.js";
import { ApiError } from "../client";
import { epubChapterBase, epubPath, fetchBookFile, searchEpub, ticketFor } from "../documents";
import { savedFile } from "../offline";
import type { DocumentText, EpubManifest, EpubTocNode, NPDocument } from "../types";
import {
  buildPages,
  buildTimeline,
  chapterAt,
  chapterLengths,
  chapterOf,
  detectLanguage,
  packPosition,
  pageLabelAt,
  partAt,
  partBlocks,
  searchQuery,
  searchWord,
  searchWords,
  sentenceEnds,
  shapeText,
  snippet,
  unpackPosition,
  type Pages,
  type TextDoc,
  type Timeline,
  type WordRange,
} from "./core";
import type { SpeechStream } from "./tts";

export interface ContentsRow {
  title: string;
  depth: number;
  /** null: the entry points nowhere in the book. */
  position: number | null;
  page: string;
}

/** Words the voice can read: all of a text document, or one chapter of a book. */
export interface Stream extends SpeechStream {
  words: readonly string[];
  /** The position of the first word. */
  start: number;
}

export interface SearchHit extends WordRange {
  before: string;
  match: string;
  after: string;
}

export interface ChapterCommand {
  type: "chapter";
  index: number;
  kind: "text" | "epub";
  [key: string]: unknown;
}

export interface Book {
  kind: "text" | "epub";
  title: string;
  author: string;
  /** "en", "it", … of the document itself; "en" when it can't be told. */
  lang: string;
  rtl: boolean;
  /** How many chapters the reading page is given. */
  parts: number;
  timeline: Timeline;
  pages: Pages;
  contents: ContentsRow[];
  /** false: one stretch of text, "left in chapter" would mean nothing. */
  hasChapters: boolean;
  locate(position: number): { part: number; word: number };
  position(part: number, word: number): number;
  chapterTitle(position: number): string;
  chapter(part: number): Promise<ChapterCommand>;
  /** The words around a position for the voice; null = not counted yet. */
  stream(position: number): Stream | null;
  /** The same, however long it takes to count them. */
  loadStream(position: number): Promise<Stream>;
  /** Whether the voice says "equation" for one. The streams given out before stay as they were. */
  sayEquations(on: boolean): void;
  /** A range as text, as far as its words are known. */
  excerpt(start: number, end: number): string;
  search(query: string, signal: AbortSignal): Promise<{ hits: SearchHit[]; more: boolean }>;
  /** Where a quoted passage (one of Ask's sources) stands. */
  find(excerpt: string): Promise<WordRange | null>;
}

const isRtl = (lang: string) => /^(ar|he|fa|ur|yi)\b/i.test(lang);
const authorOf = (doc: NPDocument, own?: string[]) => (doc.meta?.authors?.length ? doc.meta.authors : (own ?? [])).join(", ");
const breathe = () => new Promise<void>((r) => setTimeout(r, 0));

/** Three stretches of a quotation to look for: its start, its middle, and a shorter start (a source can be cut mid-word). */
function probes(excerpt: string): string[][] {
  const q = searchQuery(excerpt.slice(0, 600).replace(/…/g, " ")).slice(0, 60);
  if (q.length < 3) return q.length ? [q] : [];
  const mid = Math.floor(q.length / 2);
  return [q.slice(0, 9), q.slice(mid, mid + 7), q.slice(1, 6)].filter((p) => p.length >= 3);
}

// ---- text ------------------------------------------------------------------------------

export class TextBook implements Book {
  readonly kind = "text" as const;
  readonly title: string;
  readonly author: string;
  readonly lang: string;
  readonly rtl: boolean;
  readonly parts: number;
  readonly timeline: Timeline;
  readonly pages: Pages;
  readonly contents: ContentsRow[];
  readonly hasChapters: boolean;
  private doc: TextDoc;
  private all: Stream;
  private index: Promise<string[]> | null = null;

  constructor(doc: NPDocument, data: DocumentText, sayEquations: boolean) {
    const d = shapeText(data);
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
    this.all = { speech: d.speech, words: d.words, sentenceEnd: d.ends, paraOf: d.paraOf, start: 0 };
    if (!sayEquations) this.sayEquations(false);
  }

  sayEquations(on: boolean) {
    const speech = [...this.all.speech];
    for (const e of this.doc.equations) speech[e.word] = on ? "equation" : "";
    this.all = { ...this.all, speech };
  }

  get empty() {
    return this.doc.words.length === 0;
  }
  get hasEquations() {
    return this.doc.equations.length > 0;
  }

  locate(position: number) {
    const part = partAt(this.doc, position);
    return { part, word: Math.max(0, position - this.doc.parts[part].start) };
  }
  position(part: number, word: number) {
    return (this.doc.parts[part]?.start ?? 0) + word;
  }
  chapterTitle(position: number) {
    const c = chapterAt(this.doc, position);
    return c >= 0 ? this.doc.chapters[c].title : "";
  }
  async chapter(part: number): Promise<ChapterCommand> {
    return { type: "chapter", index: part, kind: "text", title: this.chapterTitle(this.doc.parts[part].start) || this.title, lang: this.lang, blocks: partBlocks(this.doc, part) };
  }
  stream() {
    return this.all;
  }
  async loadStream() {
    return this.all;
  }
  excerpt(start: number, end: number) {
    return this.doc.words.slice(start, end + 1).join(" ");
  }

  /** Every word as search compares it, made in slices so that nothing waits for it. */
  private words(): Promise<string[]> {
    this.index ??= (async () => {
      const { words } = this.doc;
      const out: string[] = new Array(words.length);
      for (let i = 0; i < words.length; i++) {
        out[i] = searchWord(words[i]);
        if (i % 6000 === 5999) await breathe();
      }
      return out;
    })();
    return this.index;
  }

  async search(query: string, signal: AbortSignal) {
    const index = await this.words();
    if (signal.aborted) return { hits: [], more: false };
    const found = searchWords(index, query, 201);
    return { hits: found.slice(0, 200).map((h) => ({ ...h, ...snippet(this.doc.words, h.start, h.end) })), more: found.length > 200 };
  }

  async find(excerpt: string) {
    const index = await this.words();
    for (const p of probes(excerpt)) {
      const hit = searchWords(index, p, 1)[0];
      if (hit) return hit;
    }
    return null;
  }
}

// ---- EPUB ---------------------------------------------------------------------------------

/** What the reading page says about a chapter's words (host.js, "tokens"). */
export interface Tokens {
  count: number;
  words: string[];
  kinds: string[];
  pids: number[];
  glue?: number[];
}

const MAX_WORDS = 400000;

interface Counted {
  kinds: string[];
  /** Words that belong to the one before them, last first. */
  glue: number[];
  quiet: [number, number][];
  stream: Stream;
}

export class EpubBook implements Book {
  readonly kind = "epub" as const;
  readonly title: string;
  readonly author: string;
  readonly lang: string;
  readonly rtl: boolean;
  readonly parts: number;
  readonly timeline: Timeline;
  readonly pages: Pages;
  readonly contents: ContentsRow[];
  readonly hasChapters: boolean;
  private id: string;
  private hrefs: Map<string, number>;
  private counted = new Map<number, Counted>();
  private counting = new Map<number, Promise<Stream>>();
  private texts = new Map<number, Promise<string>>();

  constructor(
    doc: NPDocument,
    id: string,
    readonly manifest: EpubManifest,
    private say: boolean,
  ) {
    this.id = id;
    this.title = doc.title;
    this.author = authorOf(doc, manifest.meta?.authors);
    this.lang = (manifest.meta?.language || "").toLowerCase().split(/[-_]/)[0] || "en";
    this.rtl = isRtl(this.lang);
    this.parts = manifest.spine.length;
    this.hrefs = new Map(manifest.spine.map((s, i) => [s.href, i]));
    this.timeline = buildTimeline({ kind: "epub", chapters: manifest.spine });
    const anchors = (manifest.pageList || []).filter((p) => p.chapter !== null).map((p) => ({ page: p.page, position: packPosition(p.chapter as number, p.word) }));
    this.pages = buildPages(this.timeline, { anchors });
    this.contents = [];
    const walk = (nodes: EpubTocNode[], depth: number) => {
      for (const n of nodes || []) {
        const position = n.chapter === null || n.chapter === undefined ? null : packPosition(n.chapter, n.word);
        this.contents.push({ title: n.title || "Untitled", depth: Math.min(depth, 4), position, page: position === null ? "" : pageLabelAt(this.timeline, this.pages, position) });
        walk(n.children || [], depth + 1);
      }
    };
    walk(manifest.toc, 0);
    if (!this.contents.some((c) => c.position !== null) && this.parts > 1) {
      this.contents = manifest.spine.map((s, i) => ({ title: s.title || `Section ${i + 1}`, depth: 0, position: packPosition(i, 0), page: pageLabelAt(this.timeline, this.pages, packPosition(i, 0)) }));
    }
    this.hasChapters = this.contents.length > 1;
  }

  locate(position: number) {
    const { chapter, word } = unpackPosition(position);
    return { part: Math.min(this.parts - 1, chapter), word };
  }
  position(part: number, word: number) {
    return packPosition(part, word);
  }
  chapterTitle(position: number) {
    let title = "";
    for (const c of this.contents) if (c.position !== null && c.position <= position) title = c.title;
    return title;
  }

  /** The chapter file, from this device when it is saved here. */
  private text(part: number): Promise<string> {
    const have = this.texts.get(part);
    if (have) return have;
    const { href } = this.manifest.spine[part];
    const p = (async () => {
      const saved = await savedFile(this.id, epubPath(href));
      if (saved && typeof saved.data === "string") return withSavedFiles(this.id, href, saved.data);
      return (await fetchBookFile(this.id, href)).text();
    })();
    this.texts.set(part, p);
    p.catch(() => this.texts.delete(part));
    if (this.texts.size > 8) for (const k of this.texts.keys()) if (Math.abs(k - part) > 3) this.texts.delete(k);
    return p;
  }

  async chapter(part: number): Promise<ChapterCommand> {
    const { href } = this.manifest.spine[part];
    const [xhtml, ticket] = await Promise.all([this.text(part), ticketFor(this.id).catch(() => null)]);
    return {
      type: "chapter",
      index: part,
      kind: "epub",
      xhtml,
      base: epubChapterBase(this.id, href, ticket),
      lang: this.lang,
      title: this.chapterTitle(packPosition(part, 0)) || `Section ${part + 1}`,
    };
  }

  /** The page (or the hidden one) counted a chapter. */
  learn(part: number, t: Tokens) {
    if (this.counted.has(part) || !Array.isArray(t.words) || t.words.length > MAX_WORDS || t.kinds?.length !== t.words.length || t.pids?.length !== t.words.length) return;
    const words = t.words.map((w) => String(w).slice(0, 200));
    const paraOf = Int32Array.from(t.pids, (p) => Number(p) || 0);
    this.counted.set(part, {
      kinds: t.kinds,
      glue: [...(t.glue ?? [])].sort((a, b) => b - a),
      quiet: [],
      stream: { words, speech: words, paraOf, sentenceEnd: sentenceEnds(words, paraOf, (i) => t.kinds[i] !== "w"), start: packPosition(part, 0) },
    });
    this.voice(part);
  }

  /** Hidden text and note numbers: counted, not spoken. */
  hush(part: number, ranges: [number, number][]) {
    const c = this.counted.get(part);
    if (!c) return;
    c.quiet = ranges;
    this.voice(part);
  }

  sayEquations(on: boolean) {
    this.say = on;
    for (const part of this.counted.keys()) this.voice(part);
  }

  /** What is said for each word of a chapter. */
  private voice(part: number) {
    const c = this.counted.get(part) as Counted;
    const speech = c.stream.words.map((w, i) => (c.kinds[i] === "w" ? w : c.kinds[i] === "eq" && this.say ? "equation" : ""));
    for (const [from, to] of c.quiet) speech.fill("", from, to + 1);
    // "un" + "likely" are two words to count and one to say.
    for (const i of c.glue) {
      if (i <= 0 || i >= speech.length) continue;
      speech[i - 1] += speech[i];
      speech[i] = "";
    }
    c.stream = { ...c.stream, speech };
  }

  stream(position: number) {
    return this.counted.get(this.locate(position).part)?.stream ?? null;
  }
  loadStream(position: number): Promise<Stream> {
    const { part } = this.locate(position);
    const have = this.counted.get(part);
    if (have) return Promise.resolve(have.stream);
    let p = this.counting.get(part);
    if (!p) {
      p = this.chapter(part)
        .then((c) => countWords(c, (t) => this.learn(part, t), (r) => this.hush(part, r)))
        .then(() => {
          const c = this.counted.get(part);
          if (!c) throw new ApiError("This chapter couldn’t be read.", 0);
          return c.stream;
        })
        .finally(() => this.counting.delete(part));
      this.counting.set(part, p);
    }
    return p;
  }

  excerpt(start: number, end: number) {
    const s = this.stream(start);
    if (!s) return "";
    return s.words
      .slice(start - s.start, end - s.start + 1)
      .filter((w) => w !== "[image]" && w !== "[equation]")
      .join(" ");
  }

  async search(query: string, signal: AbortSignal) {
    const r = await searchEpub(this.id, query, signal);
    return {
      hits: r.hits.map((h) => ({ start: packPosition(h.chapter, h.start), end: packPosition(h.chapter, h.end), before: h.before, match: h.match, after: h.after })),
      more: r.more,
    };
  }

  async find(excerpt: string) {
    for (const p of probes(excerpt)) {
      const h = (await searchEpub(this.id, p.join(" "))).hits[0];
      if (h) return { start: packPosition(h.chapter, h.start), end: packPosition(h.chapter, h.end) };
    }
    return null;
  }

  /** A link in the book → a place in it, or null when it leads out of it. */
  resolve(href: string): { part: number; anchor: string | null } | null {
    let url: URL;
    try {
      url = new URL(href);
    } catch {
      return null;
    }
    const at = url.pathname.indexOf(`/documents/${encodeURIComponent(this.id)}/epub/`);
    if (at < 0) return null;
    const decode = (s: string) => {
      try {
        return decodeURIComponent(s);
      } catch {
        return s;
      }
    };
    const path = url.pathname.slice(at).replace(/^\/documents\/[^/]+\/epub\/(?:t\/[^/]+\/)?/, "").split("/").map(decode).join("/");
    const part = this.hrefs.get(path);
    return part === undefined ? null : { part, anchor: url.hash ? decode(url.hash.slice(1)) : null };
  }
}

/** Where a file named in a book's file lies: "../images/a.png" from "Text/ch1.xhtml" → "images/a.png". */
export function bookPath(from: string, ref: string): string | null {
  if (!ref || /^[a-z][a-z0-9+.-]*:|^\/\/|^#/i.test(ref)) return null;
  try {
    const u = new URL(ref, `http://book/${from.split("/").map(encodeURIComponent).join("/")}`);
    return u.pathname.slice(1).split("/").map(decodeURIComponent).join("/");
  } catch {
    return null;
  }
}

const REFERENCE = /(\s(?:src|xlink:href|href|poster)\s*=\s*)("([^"]*)"|'([^']*)')/g;
const CSS_URL = /url\(\s*(?:"([^"]*)"|'([^']*)'|([^'")\s]*))\s*\)/g;
const CSS_IMPORT = /@import\s+(?:url\(\s*)?(?:"([^"]*)"|'([^']*)'|([^'")\s;]+))\s*\)?\s*([^;]*);/g;
const PICTURE_OR_STYLE = /\.(?:css|png|jpe?g|gif|webp|svg|avif)$/i;

/** The files a chapter (or a style sheet) needs to look right. */
export function filesIn(from: string, source: string): string[] {
  const out = new Set<string>();
  const add = (ref: string) => {
    const path = bookPath(from, ref.replace(/&amp;/g, "&").split("#")[0]);
    if (path) out.add(path);
  };
  if (/\.css$/i.test(from)) {
    for (const rule of [CSS_URL, CSS_IMPORT]) for (const m of source.matchAll(rule)) add(m[1] ?? m[2] ?? m[3] ?? "");
  } else {
    for (const m of source.matchAll(REFERENCE)) {
      const ref = m[3] ?? m[4] ?? "";
      if (PICTURE_OR_STYLE.test(ref.split(/[?#]/)[0])) add(ref);
    }
  }
  return [...out];
}

const dataUrl = (blob: Blob) =>
  new Promise<string>((resolve, reject) => {
    const r = new FileReader();
    r.onload = () => resolve(String(r.result));
    r.onerror = () => reject(r.error);
    r.readAsDataURL(blob);
  });

const inMedia = (css: string, media: string) => (media.trim() ? `@media ${media.trim()} {\n${css}\n}` : css);

/**
 * A saved chapter with its saved pictures and styles inside: the chapter's
 * page can't read this browser's storage itself. Styles go in as <style>
 * (its policy allows no data: style sheets), pictures as data: addresses.
 */
async function withSavedFiles(id: string, href: string, xhtml: string): Promise<string> {
  const picture = async (path: string): Promise<string | null> => {
    const f = await savedFile(id, epubPath(path));
    return f ? dataUrl(typeof f.data === "string" ? new Blob([f.data], { type: f.type }) : f.data) : null;
  };
  const sheet = async (path: string, depth: number): Promise<string | null> => {
    const f = depth < 4 ? await savedFile(id, epubPath(path)) : null;
    if (!f) return null;
    const css = typeof f.data === "string" ? f.data : await f.data.text();
    const inside = await loadAll(filesIn(path, css), depth + 1);
    const get = (ref: string) => inside.get(bookPath(path, ref) ?? "");
    return css
      .replace(CSS_IMPORT, (all: string, a?: string, b?: string, c?: string, media = "") => {
        const text = get(a ?? b ?? c ?? "");
        return text === undefined ? all : inMedia(text, media);
      })
      .replace(CSS_URL, (all: string, a?: string, b?: string, c?: string) => {
        const url = get(a ?? b ?? c ?? "");
        return url === undefined ? all : `url("${url}")`;
      });
  };
  const loadAll = async (paths: string[], depth: number) => {
    const out = new Map<string, string>();
    for (const path of paths) {
      const data = await (/\.css$/i.test(path) ? sheet(path, depth) : picture(path)).catch(() => null);
      if (data !== null) out.set(path, data);
    }
    return out;
  };

  const files = await loadAll(filesIn(href, xhtml), 0);
  const fileFor = (ref: string) => files.get(bookPath(href, ref.replace(/&amp;/g, "&").split("#")[0]) ?? "");
  const attribute = (tag: string, name: string) => {
    const m = new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, "i").exec(tag);
    return m?.[1] ?? m?.[2] ?? "";
  };
  return xhtml
    .replace(/<link\b[^>]*>/gi, (tag) => {
      const css = /\bstylesheet\b/i.test(attribute(tag, "rel")) && !/\balternate\b/i.test(attribute(tag, "rel")) ? fileFor(attribute(tag, "href")) : undefined;
      return css === undefined ? tag : `<style>${inMedia(css, attribute(tag, "media")).replace(/<\/(style)/gi, "<\\/$1")}</style>`;
    })
    .replace(REFERENCE, (all, name: string, _q: string, a?: string, b?: string) => {
      const url = fileFor(a ?? b ?? "");
      return url === undefined || !url.startsWith("data:") ? all : `${name}"${url}"`;
    });
}

/** Count a chapter's words with the reading page's own rule, in a page nobody sees. */
function countWords(chapter: ChapterCommand, onTokens: (t: Tokens) => void, onQuiet: (r: [number, number][]) => void): Promise<void> {
  return new Promise((resolve, reject) => {
    const key = randomNonce();
    const el = document.createElement("iframe");
    el.setAttribute("sandbox", "allow-scripts");
    el.setAttribute("aria-hidden", "true");
    el.tabIndex = -1;
    el.style.cssText = "position:fixed;left:-9999px;top:0;width:600px;height:400px;border:0;visibility:hidden";
    const end = (error?: Error) => {
      window.removeEventListener("message", onMessage);
      window.clearTimeout(timer);
      el.remove();
      if (error) reject(error);
      else resolve();
    };
    const onMessage = (e: MessageEvent) => {
      const m = (e.data as { __npf?: { type?: string }; key?: string } | null)?.__npf;
      if (!m || e.source !== el.contentWindow || (e.data as { key?: string }).key !== key) return;
      if (m.type === "tokens") onTokens(m as unknown as Tokens);
      else if (m.type === "quiet") onQuiet((m as unknown as { ranges: [number, number][] }).ranges);
      else if (m.type === "loaded") end();
    };
    const timer = window.setTimeout(() => end(new ApiError("This chapter couldn’t be read.", 0)), 20000);
    window.addEventListener("message", onMessage);
    try {
      el.srcdoc = chapterDocument(chapter as never, { parent: window.location.origin, key, runtime: FRAME_SOURCE });
    } catch (e) {
      end(e as Error);
      return;
    }
    document.body.appendChild(el);
  });
}

/** The chapter number (from 0) in the timeline: for "left in chapter" and the sleep timer. */
export const chapterNumber = (b: Book, position: number) => chapterOf(b.timeline, position);
