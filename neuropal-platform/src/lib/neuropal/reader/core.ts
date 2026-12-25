// The shared reader rules (packages/reader, generated into lib/reader-core)
// with TypeScript types. Everything the web reader knows about positions,
// pages, marks, settings and the place comes through here.
import * as Core from "@/lib/reader-core/index.js";
import * as Place from "@/lib/reader-core/place.js";
import * as Text from "@/lib/reader-core/text.js";

export interface Timeline {
  kind: "text" | "epub";
  lengths: number[];
  starts: number[];
  total: number;
}

export interface Pages {
  real: boolean;
  anchors: { label: string; offset: number }[];
  count: number;
  last: string;
}

export type HighlightColour = "yellow" | "green" | "blue" | "pink";
export type StatusMode = "page" | "chapter" | "book" | "percent" | "none";

/** One bookmark, highlight or note, as every client and the server keep it. */
export interface Annotation {
  id: string;
  kind: "highlight" | "bookmark";
  wordStart: number;
  wordEnd: number;
  color: HighlightColour | null;
  excerpt: string;
  note: string;
  page: string | null;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export interface ReaderSettings {
  font: "skin" | "book" | "atkinson" | "inter" | "serif" | "mono" | "dyslexic";
  size: number;
  lineHeight: number;
  letterSpacing: number;
  align: "left" | "justify";
  margins: "normal" | "narrow" | "wide";
  layout: "auto" | "one" | "two" | "scroll";
  page: "theme" | "paper" | "sepia" | "dusk" | "night";
  warmth: "off" | "evening" | "always";
  highlight: "word" | "sentence" | "both" | "none";
  ruler: boolean;
  turn: "slide" | "fade" | "none";
  status: StatusMode;
  follow: boolean;
  volumeKeys: boolean;
}

export interface PageColour {
  name: ReaderSettings["page"];
  label: string;
  dark: boolean | null;
  background: string | null;
  text: string | null;
  dim: string | null;
}

export interface WordRange {
  start: number;
  end: number;
}

/** Where the person is, and what the server still has to hear (place.js has the rules). */
export interface PlaceState {
  position: number;
  at: string | null;
  known: boolean;
  /** The stamp of the server's place this device last heard of. */
  heard: string | null;
  unsent: boolean;
  moved: boolean;
  go: boolean;
  back: number | null;
  settled: number;
  seconds: number;
}

export interface KnownPlace {
  position: number;
  at: string;
}

/** A place kept on this device. */
export interface KeptPlace extends KnownPlace {
  heard?: string | null;
  unsent?: boolean;
}

export interface PlaceMessage {
  position: number | null;
  at: string | null;
  seconds: number;
}

export interface TextDoc {
  words: string[];
  speech: string[];
  equations: { word: number; tex: string | null }[];
  paragraphs: { start: number; end: number; canonical: number; kind: "text" | "heading" | "math"; text: string }[];
  paraOf: Int32Array;
  ends: Uint8Array;
  chapters: { title: string; start: number; end: number }[];
  parts: { start: number; end: number; first: number; last: number }[];
  anchors: { page: number; position: number }[];
  pageCount: number;
}

interface CoreApi {
  WORDS_PER_PAGE: number;
  HIGHLIGHTS: { name: HighlightColour; label: string; light: string; dark: string; underline: string; ink: string; inkDark: string }[];
  PAGE_COLOURS: PageColour[];
  READER_DEFAULTS: ReaderSettings;
  READER_OPTIONS: { size: { min: number; max: number; step: number }; lineHeight: { min: number; max: number; step: number }; letterSpacing: { min: number; max: number; step: number } };
  packPosition(chapter: number, word: number): number;
  unpackPosition(position: number): { chapter: number; word: number };
  buildTimeline(book: { kind: "text" | "epub"; chapters: { words: number }[] }): Timeline;
  offsetOf(t: Timeline, position: number): number;
  positionAt(t: Timeline, offset: number): number;
  chapterOf(t: Timeline, position: number): number;
  fractionOf(t: Timeline, position: number): number;
  buildPages(t: Timeline, opts?: { anchors?: { page: string | number; position: number }[]; pageCount?: number }): Pages;
  pageLabelAt(t: Timeline, pages: Pages, position: number): string;
  pageText(t: Timeline, pages: Pages, position: number): string;
  positionOfPage(t: Timeline, pages: Pages, label: string): number | null;
  wordsLeftInBook(t: Timeline, position: number): number;
  durationText(words: number, wpm: number): string;
  statusText(t: Timeline, pages: Pages, position: number, wpm: number, mode: StatusMode): string;
  nextStatus(mode: StatusMode): StatusMode;
  percentOf(t: Timeline, position: number): number;
  offerRecap(o: { lastReadAt: string | null; now: string; fraction: number }): boolean;
  searchWord(word: string): string;
  searchQuery(q: string): string[];
  searchWords(index: string[], query: string | string[], limit?: number): WordRange[];
  snippet(words: string[], start: number, end: number, radius?: number): { before: string; match: string; after: string };
  liveAnnotations(items: Annotation[]): Annotation[];
  mergeAnnotations(a: Annotation[], b: unknown[]): Annotation[];
  sortAnnotations(items: Annotation[]): Annotation[];
  laterStamp(now: string, previous: string | null): string;
  addHighlight(
    items: Annotation[],
    mark: { id: string; wordStart: number; wordEnd: number; color: HighlightColour; note?: string; page?: string | null },
    now: string,
    excerptOf: (start: number, end: number) => string,
  ): { items: Annotation[]; id: string };
  editAnnotation(items: Annotation[], id: string, patch: { color?: HighlightColour; note?: string }, now: string): Annotation[];
  deleteAnnotation(items: Annotation[], id: string, now: string): Annotation[];
  bookmarksIn(items: Annotation[], start: number, end: number): Annotation[];
  toggleBookmark(
    items: Annotation[],
    mark: { id: string; start: number; end: number; excerpt?: string; page?: string | null },
    now: string,
  ): { items: Annotation[]; added: boolean };
  reanchor(words: string[], range: { start: number; end: number; excerpt: string }): { start: number; end: number; moved: boolean } | null;
  pageWarmth(setting: ReaderSettings["warmth"], minutes: number): number;
  warmColor(hex: string, warmth: number): string;
  normalizeReaderSettings(raw: unknown): ReaderSettings;
  annotationsMarkdown(doc: { title: string; author?: string }, items: Annotation[], chapterOf?: (a: Annotation) => string): string;
}

interface PlaceApi {
  openPlace(o: { device: KeptPlace | null }): PlaceState;
  placeMayGo(kept: KeptPlace, server: KnownPlace | null): boolean;
  placeKnown(s: PlaceState, server: KnownPlace | null): PlaceState;
  placeMoved(s: PlaceState, position: number, now: string, how?: "turn" | "voice" | "jump" | "scroll"): PlaceState;
  placeRead(s: PlaceState, seconds: number): PlaceState;
  placeShown(s: PlaceState): PlaceState;
  placeBackDone(s: PlaceState): PlaceState;
  placeToSend(s: PlaceState): PlaceMessage | null;
  placeSent(s: PlaceState, sent: PlaceMessage, answer: KnownPlace | null): PlaceState;
  placeFromSession(session: unknown, kind: "text" | "epub", pack: (chapter: number, word: number) => number): KnownPlace | null;
}

interface TextApi {
  shapeText(data: { text: string; title?: string; toc?: unknown[]; pageMap?: unknown[]; pageCount?: number }): TextDoc;
  partAt(doc: TextDoc, word: number): number;
  chapterAt(doc: TextDoc, word: number): number;
  chapterLengths(doc: TextDoc): { words: number }[];
  partBlocks(doc: TextDoc, part: number): unknown[];
  sentenceEnds(words: string[], paraOf: ArrayLike<number>, atom?: (i: number) => boolean): Uint8Array;
  sentenceAt(ends: Uint8Array, i: number): [number, number];
  sentenceBefore(ends: Uint8Array, i: number): number;
  sentenceAfter(ends: Uint8Array, i: number): number;
  paragraphBefore(paraOf: ArrayLike<number>, i: number): number;
  paragraphAfter(paraOf: ArrayLike<number>, i: number): number;
  detectLanguage(words: string[]): string | null;
}

const C = Core as unknown as CoreApi;
const P = Place as unknown as PlaceApi;
const T = Text as unknown as TextApi;

export const { HIGHLIGHTS, PAGE_COLOURS, READER_DEFAULTS, READER_OPTIONS, WORDS_PER_PAGE } = C;
export const {
  packPosition,
  unpackPosition,
  buildTimeline,
  offsetOf,
  positionAt,
  chapterOf,
  fractionOf,
  buildPages,
  pageLabelAt,
  pageText,
  positionOfPage,
  wordsLeftInBook,
  durationText,
  statusText,
  nextStatus,
  percentOf,
  offerRecap,
  searchWord,
  searchQuery,
  searchWords,
  snippet,
  liveAnnotations,
  mergeAnnotations,
  sortAnnotations,
  laterStamp,
  addHighlight,
  editAnnotation,
  deleteAnnotation,
  bookmarksIn,
  toggleBookmark,
  reanchor,
  pageWarmth,
  warmColor,
  normalizeReaderSettings,
  annotationsMarkdown,
} = C;
export const { openPlace, placeKnown, placeMayGo, placeMoved, placeRead, placeShown, placeBackDone, placeToSend, placeSent, placeFromSession } = P;
export const {
  shapeText,
  partAt,
  chapterAt,
  chapterLengths,
  partBlocks,
  sentenceEnds,
  sentenceAt,
  sentenceBefore,
  sentenceAfter,
  paragraphBefore,
  paragraphAfter,
  detectLanguage,
} = T;
