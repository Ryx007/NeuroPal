// The reader of one document: everything that isn't drawing. It owns the
// book, the shared reading page (reader-core/page/host.js), the place, the
// voice, bookmarks and highlights, search, and what is open around the page.
// Components read slices of `state` (useReader.ts) and call its methods; a
// spoken word or a turned page re-renders only what shows it.
//
// The rules it follows are docs/READER-UX.md; the place's own are in
// reader-core/place.js.
import { announce } from "@/components/app/common/announce";
import type { Palette } from "@/lib/appearance";
import { withBase } from "@/lib/basePath";
import { PageView } from "@/lib/reader-core/page/host.js";
import { ApiError, errorText } from "../client";
import { epubManifest, getDocument, getProgress, getRecap, getText, pageImageUrl, reingestDocument, saveProgress, saveProgressOnExit, ticketFor, type PlaceBody } from "../documents";
import { knownDocument } from "../library";
import { offlineOn, rememberPlace, savedDocument, savedPlace, touchSaved, type SavedDocument, type SavedPlace } from "../offline";
import { prefsStore } from "../prefs";
import { PROCESSING, type Citation, type DocumentStatus, type NPDocument, type Recap } from "../types";
import { EpubBook, TextBook, type Book, type ChapterCommand, type SearchHit, type Stream, type Tokens } from "./books";
import {
  addHighlight,
  annotationsMarkdown,
  bookmarksIn,
  chapterOf,
  deleteAnnotation,
  editAnnotation,
  fractionOf,
  offsetOf,
  laterStamp,
  offerRecap,
  openPlace,
  packPosition,
  pageLabelAt,
  placeBackDone,
  placeFromSession,
  placeKnown,
  placeMoved,
  placeRead,
  placeSent,
  placeShown,
  placeToSend,
  positionAt,
  positionOfPage,
  reanchor,
  sentenceAfter,
  sentenceAt,
  sentenceBefore,
  paragraphAfter,
  paragraphBefore,
  sortAnnotations,
  toggleBookmark,
  type Annotation,
  type HighlightColour,
  type PlaceState,
} from "./core";
import { failureWords } from "./format";
import { keepOffline } from "./keep";
import { Marks } from "./marks";
import { fontCss, fontFor, pageLook, readerSettingsStore, setReaderSettings } from "./settings";
import { ReadAloud, type PlayState } from "./tts";
import { openDocuments } from "./unsent";
import { voiceFor, voicesStore } from "./voices";

export type PanelName = "contents" | "search" | "display" | "ask" | "study" | "recap" | "about" | "goto" | "more" | "speed" | "sleep" | "voice" | "note";

export interface Box {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

/** What the selection bar is about: words just selected, or a highlight that was tapped (`mark`). */
export interface Selection {
  start: number;
  end: number;
  text: string;
  box: Box | null;
  mark: string | null;
}

export interface Sleep {
  kind: "time" | "chapter";
  minutes: number;
  /** Clock time it ends (kind "time"). */
  until: number;
}

export interface VoiceNow {
  /** The listen bar is open. */
  on: boolean;
  playing: boolean;
  loading: boolean;
  message: string | null;
  /** The person turned away from the page that is being read. */
  away: boolean;
  sleep: Sleep | null;
}

export interface Problem {
  kind: "missing" | "offline" | "failed" | "error";
  text: string;
  detail: string | null;
}

export interface SearchNow {
  query: string;
  busy: boolean;
  /** null: nothing was looked for yet. */
  hits: SearchHit[] | null;
  more: boolean;
  error: string | null;
  /** The hit that was gone to last. */
  at: number;
}

export interface RecapNow {
  busy: boolean;
  /** From the server. */
  recap: Recap | null;
  /** Without it: the last sentences before this place, and the latest highlights. */
  local: { text: string; marks: Annotation[] } | null;
  note: string | null;
}

export interface Toast {
  id: number;
  text: string;
  undo: (() => void) | null;
}

export interface ReaderState {
  phase: "opening" | "open" | "preparing" | "problem";
  problem: Problem | null;
  doc: NPDocument | null;
  book: Book | null;
  /** Shown from this device's copy because the server can't be asked. */
  offline: boolean;
  /** Where the person (or the voice) is. */
  position: number;
  /** The words on the screen. */
  first: number;
  last: number;
  atStart: boolean;
  atEnd: boolean;
  /** "Back to page …" */
  back: number | null;
  skim: boolean;
  /** Wide layout: the slim bars are there. */
  bars: boolean;
  panel: PanelName | null;
  selection: Selection | null;
  marks: Annotation[];
  voice: VoiceNow;
  voiceAt: number | null;
  /** Original pages: the one in view; null = flowing text. */
  original: number | null;
  offerRecap: boolean;
  recap: RecapNow;
  finished: boolean;
  search: SearchNow;
  toast: Toast | null;
  /** The type size while two fingers change it. */
  pinching: number | null;
}

const CLOSED_VOICE: VoiceNow = { on: false, playing: false, loading: false, message: null, away: false, sleep: null };

const START: ReaderState = {
  phase: "opening",
  problem: null,
  doc: null,
  book: null,
  offline: false,
  position: 0,
  first: 0,
  last: 0,
  atStart: true,
  atEnd: false,
  back: null,
  skim: false,
  bars: true,
  panel: null,
  selection: null,
  marks: [],
  voice: CLOSED_VOICE,
  voiceAt: null,
  original: null,
  offerRecap: false,
  recap: { busy: false, recap: null, local: null, note: null },
  finished: false,
  search: { query: "", busy: false, hits: null, more: false, error: null, at: -1 },
  toast: null,
  pinching: null,
};

const POLL_MS = 3000;
/** Reading without touching anything still counts as reading for this long. */
const IDLE_READER_S = 180;
const PAGE_KINDS = ["pdf", "arxiv"];

const nowIso = () => new Date().toISOString();
const isProcessing = (s: string | undefined) => PROCESSING.includes(s as DocumentStatus);
const uuid = () =>
  typeof crypto.randomUUID === "function"
    ? crypto.randomUUID()
    : // (an http:// address on the home network has no randomUUID)
      "10000000-1000-4000-8000-100000000000".replace(/[018]/g, (c) => (Number(c) ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (Number(c) / 4)))).toString(16));
const wait = (ms: number) => new Promise<void>((r) => window.setTimeout(r, ms));

type PageEvent = { type: string; [key: string]: unknown };

export class Reader {
  state: ReaderState = START;
  private listeners = new Set<() => void>();
  private life = new AbortController();

  private view: PageView | null = null;
  private shownBook: Book | null = null;
  private look: { palette: Palette; skin: string; still: boolean } | null = null;
  private styleKey = "";
  private insets = { top: 24, bottom: 64 };
  private skimBars = { top: 64, bottom: 150 };

  private place: PlaceState = openPlace({ device: null });
  private placeReady: Promise<void> = Promise.resolve();
  private placeTimer = 0;
  private firstUnsent = 0;
  private placeFails = 0;
  /** The server has said once where the person was. Until then it is told nothing: that would bury what it knows. */
  private answered = false;
  private keptAt = 0;
  private lastActive = 0;
  private lastReadAt: string | null = null;

  private marks: Marks;
  private engine: ReadAloud;
  private stream: Stream | null = null;
  private carry = 0;
  private sleepTimer = 0;
  private settingsTimer = 0;
  private searching: AbortController | null = null;
  private pollTimer = 0;
  private toastTimer = 0;
  private stamp: string | null = null;
  private offs: (() => void)[] = [];
  private toastId = 0;
  private started = false;
  private docOnce: Promise<NPDocument> | null = null;

  constructor(
    readonly id: string,
    private initial: { ask?: boolean; listen?: boolean } = {},
  ) {
    this.marks = new Marks(id, (marks) => {
      this.set({ marks });
      this.paintMarks();
    });
    this.engine = new ReadAloud({
      onWord: (i) => this.spoke(i),
      onState: (s, message) => this.voiceState(s, message),
      onEnd: (why) => this.voiceEnded(why),
    });
  }

  // ---- the store ------------------------------------------------------------------

  subscribe = (listener: () => void) => {
    this.listeners.add(listener);
    return () => {
      this.listeners.delete(listener);
    };
  };

  private set(patch: Partial<ReaderState>) {
    const s = this.state;
    if ((Object.keys(patch) as (keyof ReaderState)[]).every((k) => Object.is(s[k], patch[k]))) return;
    this.state = { ...s, ...patch };
    this.listeners.forEach((l) => l());
  }

  private setVoice(patch: Partial<VoiceNow>) {
    const v = this.state.voice;
    if ((Object.keys(patch) as (keyof VoiceNow)[]).some((k) => !Object.is(v[k], patch[k]))) this.set({ voice: { ...v, ...patch } });
  }

  private tell(m: PageEvent) {
    this.view?.receive(m);
  }

  // ---- life ---------------------------------------------------------------------------

  start() {
    this.life = new AbortController();
    openDocuments.add(this.id);
    const { signal } = this.life;
    const on = (target: EventTarget, name: string, fn: () => void) => target.addEventListener(name, fn, { signal });
    on(document, "visibilitychange", () => (document.hidden ? this.leaving(false) : this.returned()));
    on(window, "pagehide", () => {
      this.engine.pause();
      this.leaving(true);
    });
    on(window, "online", () => this.returned());
    this.offs = [
      readerSettingsStore.subscribe(() => this.restyle()),
      prefsStore.subscribe(() => this.voiceSettings(350)),
      // Voices arrive late in Chrome: until then the language decides.
      voicesStore.subscribe(() => this.voiceSettings(0)),
    ];
    // The page follows the evening, a little at a time.
    const evening = window.setInterval(() => this.restyle(), 5 * 60000);
    this.offs.push(() => window.clearInterval(evening));
    this.lastActive = performance.now();
    void this.load();
  }

  stop() {
    this.life.abort();
    openDocuments.delete(this.id);
    this.leaving(false);
    this.marks.stop();
    this.engine.destroy();
    this.offs.forEach((off) => off());
    this.offs = [];
    this.searching?.abort();
    this.shownBook = null;
    this.stream = null;
    this.started = false;
    this.answered = false;
    this.docOnce = null;
    for (const t of [this.placeTimer, this.pollTimer, this.toastTimer, this.sleepTimer, this.settingsTimer]) window.clearTimeout(t);
    this.state = START;
  }

  /** The reading page moves into `el`. Returns how to take it out. */
  mount(el: HTMLElement) {
    const view = new PageView(el, (e: object) => this.onPage(e as PageEvent), {
      labels: { retry: "Try again", chapter: (n: number) => `Chapter ${n}` },
      ...(mathHere ? { renderMath: mathHere.render, mathCss: mathHere.css } : {}),
    });
    this.view = view;
    this.styleKey = "";
    this.shownBook = null;
    this.restyle();
    this.showBook();
    return () => {
      view.destroy();
      if (this.view === view) this.view = null;
    };
  }

  // ---- opening ----------------------------------------------------------------------------

  private async load() {
    const { signal } = this.life;
    const [saved, place] = await Promise.all([savedDocument(this.id), savedPlace(this.id)]);
    if (signal.aborted) return;
    this.place = openPlace({ device: place });
    void this.marks.load().then(async () => {
      if (signal.aborted) return;
      this.repair();
      await this.marks.sync();
      this.repair();
    });

    let asked: () => void = () => undefined;
    this.placeReady = new Promise((r) => (asked = r));
    void this.askPlace().finally(asked);

    const known = knownDocument(this.id) ?? saved?.doc ?? null;
    if (known) this.set({ doc: known });
    if (saved) {
      await this.openSaved(saved);
      if (signal.aborted) return;
    }
    // Known from the library list: its text can be on the way while the
    // server is asked how the document is now.
    const early = !saved && known && known.type !== "epub" && !isProcessing(known.status) ? getText(this.id, signal) : null;
    early?.catch(() => undefined);
    await this.check(early);
  }

  private bookFrom(doc: NPDocument, text: SavedDocument["text"], manifest: SavedDocument["manifest"]): Book | null {
    const say = prefsStore.get().equations === "say";
    if (manifest) return Array.isArray(manifest.spine) && manifest.spine.length ? new EpubBook(doc, this.id, manifest, say) : null;
    if (!text) return null;
    const b = new TextBook(doc, text, say);
    return b.empty ? null : b;
  }

  private async openSaved(saved: SavedDocument) {
    const book = this.bookFrom(saved.doc, saved.text, saved.manifest);
    if (!book) return;
    this.stamp = saved.stamp;
    void touchSaved(this.id);
    await this.openBook(book, saved.doc, this.place.known ? 0 : 1200);
  }

  private askDocument(): Promise<NPDocument> {
    this.docOnce ??= getDocument(this.id, this.life.signal).finally(() => {
      this.docOnce = null;
    });
    return this.docOnce;
  }

  /** Ask the server for the document, open what there is, and look again while it is being prepared. */
  private async check(early: ReturnType<typeof getText> | null = null) {
    const { signal } = this.life;
    window.clearTimeout(this.pollTimer);
    const later = () => {
      if (!signal.aborted) this.pollTimer = window.setTimeout(() => (document.hidden ? later() : void this.check()), POLL_MS);
    };
    let doc: NPDocument;
    try {
      doc = await this.askDocument();
    } catch (e) {
      if (signal.aborted) return;
      if (this.state.book) {
        this.set({ offline: e instanceof ApiError && e.offline });
        if (isProcessing(this.state.doc?.status)) later();
        return;
      }
      this.trouble(e);
      return;
    }
    if (signal.aborted) return;
    const was = this.state.doc?.status;
    if (isProcessing(was) && doc.status === "ready") announce(`“${doc.title}” is ready.`);
    this.set({ doc, offline: false });

    const stamp = doc.ingestFinishedAt ?? null;
    if (!this.state.book || (doc.type !== "epub" && doc.status === "ready" && stamp !== this.stamp)) {
      try {
        const [text, manifest] = doc.type === "epub" ? [null, await epubManifest(this.id, signal)] : [await (early ?? getText(this.id, signal)), null];
        if (signal.aborted) return;
        const book = this.bookFrom(doc, text, manifest);
        if (book) {
          this.stamp = stamp;
          await this.openBook(book, doc, 2500);
          if (text && doc.status === "ready") keepOffline({ id: this.id, doc, stamp, text, manifest: null }, signal);
        } else if (!isProcessing(doc.status)) {
          this.set({ phase: "problem", problem: { kind: "failed", text: "No readable text was found in this document.", detail: null } });
        }
      } catch (e) {
        if (signal.aborted) return;
        if (e instanceof ApiError && e.status === 409 && !this.state.book) {
          if (doc.status === "failed") {
            const words = failureWords(doc);
            this.set({ phase: "problem", problem: { kind: "failed", text: words.summary, detail: words.detail } });
          } else this.set({ phase: "preparing" });
        } else if (!this.state.book) this.trouble(e);
      }
    }
    const { book } = this.state;
    if (book instanceof EpubBook) keepOffline({ id: this.id, doc, stamp, text: null, manifest: book.manifest }, signal);
    if (isProcessing(doc.status)) later();
  }

  private trouble(e: unknown) {
    const status = e instanceof ApiError ? e.status : -1;
    const problem: Problem =
      status === 404 || status === 400
        ? { kind: "missing", text: "This document isn’t in your library any more, or the link is wrong.", detail: null }
        : status === 0
          ? { kind: "offline", text: "This document isn’t on this device yet. Connect once to open it.", detail: null }
          : { kind: "error", text: `This document couldn’t be opened. ${errorText(e)}`, detail: null };
    this.set({ phase: "problem", problem });
  }

  retry() {
    this.set({ phase: "opening", problem: null });
    void this.askPlace();
    void this.check();
  }

  async processAgain() {
    try {
      await reingestDocument(this.id);
      announce("Processing again.");
      this.set({ phase: "preparing", problem: null });
      window.clearTimeout(this.pollTimer);
      this.pollTimer = window.setTimeout(() => void this.check(), 1200);
    } catch (e) {
      this.say(errorText(e));
    }
  }

  /** A book is here: show it where the person was. Waits a moment for the server to say where that is. */
  private async openBook(book: Book, doc: NPDocument, patience: number) {
    const { signal } = this.life;
    // Equations drawn right the first time, if what draws them comes quickly.
    const maths = book instanceof TextBook && book.hasEquations ? Promise.race([this.loadMath(), wait(400)]) : null;
    await Promise.all([Promise.race([this.placeReady, wait(patience)]), maths]);
    if (signal.aborted) return;
    const again = this.state.book !== null;
    if (this.state.voice.on) this.stopVoice();
    this.stream = null;
    this.place = placeShown(this.place);
    this.dropNearBack(book);
    const position = within(book, this.place.position);
    this.shownBook = null;
    this.set({ book, doc, phase: "open", problem: null, position, first: position, last: position, back: this.place.back });
    this.repair();
    this.showBook();
    if (this.place.unsent) void this.sendPlace();
    if (again || this.started) return;
    this.started = true;
    this.set({ offerRecap: offerRecap({ lastReadAt: this.lastReadAt, now: nowIso(), fraction: fractionOf(book.timeline, position) }) });
    if (this.initial.ask) this.open("ask");
    else if (this.initial.listen) this.listen();
    this.initial = {};
  }

  private showBook() {
    const { book, position } = this.state;
    if (!this.view || !book || this.shownBook === book || !this.look) return;
    this.shownBook = book;
    this.restyle();
    const { part, word } = book.locate(position);
    this.tell({ type: "open", chapters: book.parts, at: { chapter: part, word } });
    this.paintMarks();
  }

  /** A document processed again: highlights look for their words. */
  private repair() {
    const { book } = this.state;
    if (book?.kind !== "text") return;
    const { words } = book.stream(0) as Stream;
    const at = nowIso();
    let moved = false;
    const next = this.marks.all.map((a) => {
      if (a.deletedAt || !a.excerpt) return a;
      const hit = reanchor(words as string[], { start: a.wordStart, end: a.wordEnd, excerpt: a.excerpt });
      if (!hit?.moved) return a;
      moved = true;
      return { ...a, wordStart: hit.start, wordEnd: a.kind === "bookmark" ? hit.start : hit.end, updatedAt: laterStamp(at, a.updatedAt) };
    });
    if (moved) this.marks.change(sortAnnotations(next));
  }

  // ---- the look ------------------------------------------------------------------------------

  setLook(palette: Palette, skin: string, still: boolean) {
    this.look = { palette, skin, still };
    this.restyle();
    this.showBook();
  }

  /** Room the app keeps free above and below the text. */
  setInsets(top: number, bottom: number) {
    if (top === this.insets.top && bottom === this.insets.bottom) return;
    this.insets = { top, bottom };
    this.restyle();
  }

  private restyle() {
    if (!this.look || !this.view) return;
    const settings = readerSettingsStore.get();
    const { palette, skin, still } = this.look;
    const font = fontFor(settings, skin, this.state.book?.kind === "epub");
    const look = pageLook(settings, palette, { fontFamily: font.family, reduceMotion: still, now: new Date() });
    const key = JSON.stringify([settings, look, this.insets]);
    if (key === this.styleKey) return;
    this.styleKey = key;
    const send = (css?: string) => this.tell({ type: "style", settings, look, insets: this.insets, ...(css === undefined ? {} : { fontCss: css }) });
    send(font.file ? undefined : "");
    this.tell({ type: "ruler", on: settings.ruler });
    if (font.file) {
      fontCss(font.file).then(
        (css) => {
          if (this.styleKey === key) send(css);
        },
        () => undefined, // the system face reads well too
      );
    }
  }

  // ---- the page speaks -------------------------------------------------------------------------

  private onPage(e: PageEvent) {
    const { book } = this.state;
    const m = e as Record<string, never> & PageEvent;
    switch (e.type) {
      case "need":
      case "retry":
        if (book) this.giveChapter(book, Number(m.chapter));
        break;
      case "needMath":
        void this.loadMath();
        break;
      case "tokens":
        if (book instanceof EpubBook) book.learn(Number(m.chapter), e as unknown as Tokens);
        break;
      case "quiet":
        if (book instanceof EpubBook) book.hush(Number(m.chapter), (e as unknown as { ranges: [number, number][] }).ranges);
        break;
      case "page":
        if (book) this.turned(book, e as unknown as PageNow);
        break;
      case "tap":
        this.tapped(e as unknown as Tap);
        break;
      case "corner":
        this.bookmark();
        break;
      case "leaveSkim":
        this.set({ skim: false });
        this.sendSkim();
        break;
      case "select":
        if (book) this.selected(book, e as unknown as Selected);
        break;
      case "mark": {
        const a = this.state.marks.find((x) => x.id === String(m.id));
        if (a) this.set({ selection: { start: a.wordStart, end: a.wordEnd, text: a.excerpt, box: e.box as Box | null, mark: a.id } });
        break;
      }
      case "jump":
        if (book) this.place = placeMoved(this.place, book.position(Number(m.chapter), Number(m.first)), nowIso(), "turn");
        break;
      case "link":
        this.followLink(String(m.href), !!m.external);
        break;
      case "key":
        // The app's own keys (c, g h, ?) work inside the page as well: one way for all of them.
        window.dispatchEvent(new KeyboardEvent("keydown", { key: String(m.key), shiftKey: !!m.shift, cancelable: true }));
        break;
      case "pinch":
        this.pinch(Number(m.scale), !!m.done);
        break;
      case "haptic":
        navigator.vibrate?.(12);
        break;
      case "bounds":
        if (Number(m.dir) > 0) this.finish();
        else announce("This is the first page.");
        break;
      default:
    }
  }

  private giveChapter(book: Book, index: number) {
    book.chapter(index).then(
      (c: ChapterCommand) => {
        if (this.state.book === book) this.tell(c);
      },
      (e: unknown) => {
        if (this.state.book !== book) return;
        const gone = e instanceof ApiError && e.offline;
        this.tell({ type: "chapterError", index, message: gone ? "This chapter isn’t on this device yet. Connect to load it." : `This chapter couldn’t be loaded. ${errorText(e)}` });
      },
    );
  }

  private async loadMath() {
    const kit = await mathKit().catch(() => null);
    if (kit) this.tell({ type: "mathKit", css: kit.css, renderMath: kit.render });
  }

  private turned(book: Book, m: PageNow) {
    const first = book.position(m.chapter, m.first);
    const last = book.position(m.chapter, m.last);
    const atStart = m.atStart && m.chapter === 0;
    const atEnd = m.atEnd && m.chapter === book.parts - 1;
    const { voice, voiceAt } = this.state;
    const byHand = m.reason === "turn" || m.reason === "scroll" || m.reason === "link";
    const reading = voice.on && voice.playing && voiceAt !== null;
    const away = reading && (voiceAt < first || voiceAt > last);
    this.set({ first, last, atStart, atEnd, ...(byHand ? { finished: false, selection: null } : {}) });

    if (byHand || m.reason === "go") {
      if (voice.on) this.setVoice({ away });
      if (!reading) {
        const target = this.place.position;
        // A place that was gone to stays what it is while it is on the
        // screen; reading on by eye is the first word there.
        if (byHand || target < first || target > last) {
          this.place = placeMoved(this.place, first, nowIso(), m.reason === "scroll" ? "scroll" : m.reason === "link" ? "jump" : "turn");
          this.moved(true);
        }
        if (m.reason === "turn") announce(`Page ${pageLabelAt(book.timeline, book.pages, first)}`);
      }
      this.active();
    } else if (m.reason === "voice" && voice.away) this.setVoice({ away: false });
    this.ribbon();
  }

  private tapped(t: Tap) {
    const { voice, selection, book, skim } = this.state;
    if (!book) return;
    if (selection) {
      this.set({ selection: null });
      return;
    }
    // One tap always calls the controls. Two quick ones on a word send the voice there; a click does, too.
    if (voice.on && t.word >= 0 && (t.double || t.mouse)) {
      this.listen(book.position(t.chapter, t.word));
      return;
    }
    const width = this.view?.size.w ?? 1;
    // A mouse has no swipe: the sides of the page turn it, as they do for a finger.
    if (t.mouse && t.word < 0 && (t.x < width * 0.22 || t.x > width * 0.78)) {
      this.turn(t.x < width / 2 ? (book.rtl ? 1 : -1) : book.rtl ? -1 : 1);
      return;
    }
    if (this.wide) this.set({ bars: true });
    else this.setSkim(!skim);
  }

  private selected(book: Book, s: Selected) {
    if (s.none || !s.done) {
      if (this.state.selection && !this.state.selection.mark) this.set({ selection: null });
      return;
    }
    this.set({ selection: { start: book.position(s.chapter, s.start), end: book.position(s.chapter, s.end), text: s.text, box: s.box, mark: null } });
  }

  private followLink(href: string, external: boolean) {
    const { book } = this.state;
    const inside = book instanceof EpubBook ? book.resolve(href) : null;
    if (inside) {
      this.tell({ type: "go", chapter: inside.part, ...(inside.anchor ? { anchor: inside.anchor } : { word: 0 }) });
      if (this.state.voice.playing) return;
      this.place = placeMoved(this.place, packPosition(inside.part, 0), nowIso(), "jump");
      this.moved(true);
      return;
    }
    if (external && /^https?:\/\//i.test(href)) window.open(href, "_blank", "noopener,noreferrer");
    else if (external && /^(mailto|tel):/i.test(href)) window.location.href = href;
  }

  private pinch(scale: number, done: boolean) {
    const { size } = readerSettingsStore.get();
    const next = Math.min(40, Math.max(14, Math.round(size * scale)));
    this.set({ pinching: done ? null : next });
    if (done && next !== size) setReaderSettings({ size: next });
  }

  // ---- moving ------------------------------------------------------------------------------------

  turn(dir: 1 | -1) {
    if (this.state.finished) {
      if (dir < 0) this.set({ finished: false });
      return;
    }
    if (this.state.original !== null) this.showOriginal(this.state.original + dir);
    else this.tell({ type: "turn", dir });
  }

  /** Go to a position. Far away is a jump: the way back stays. */
  go(position: number, opts: { flash?: [number, number]; back?: boolean } = {}) {
    const { book, first, last, voice } = this.state;
    if (!book) return;
    const { part, word } = book.locate(position);
    const from = book.position(part, 0);
    this.set({ finished: false, selection: null, original: null });
    this.tell({ type: "go", chapter: part, word, ...(opts.flash ? { flash: [opts.flash[0] - from, opts.flash[1] - from] } : {}) });
    announce(`Page ${pageLabelAt(book.timeline, book.pages, position)}`);
    // While the voice reads, the place is the voice's: this is only a look elsewhere.
    if (voice.playing) return;
    const here = position >= first && position <= last;
    const near = apart(book, position, this.place.position) < NEAR;
    this.place = placeMoved(this.place, position, nowIso(), here || near || opts.back ? "turn" : "jump");
    if (opts.back) this.place = placeBackDone(this.place);
    this.moved(true);
  }

  /** false when the document has no such page. */
  goToPage(label: string): boolean {
    const { book } = this.state;
    const to = book ? positionOfPage(book.timeline, book.pages, label) : null;
    if (to === null) return false;
    this.go(to);
    return true;
  }

  /** The first or the last page. */
  edge(which: "first" | "last") {
    const { book } = this.state;
    if (!book) return;
    // Not by counting words: a cover has none.
    const last = book.parts - 1;
    this.go(which === "first" ? book.position(0, 0) : book.kind === "text" ? book.timeline.total - 1 : book.position(last, Math.max(0, book.timeline.lengths[last] - 1)));
  }

  goBack() {
    const { back } = this.state;
    if (back !== null) this.go(back, { back: true });
  }
  dropBack() {
    this.place = placeBackDone(this.place);
    this.set({ back: null });
  }

  /** The place changed: show it, keep it here, tell the server soon. */
  private moved(byHand: boolean) {
    const { book } = this.state;
    // There again by oneself: nothing to lead back to.
    if (book && this.place.back !== null && apart(book, this.place.position, this.place.back) < NEAR) this.place = placeBackDone(this.place);
    const { position, back } = this.place;
    this.set({ position, back });
    const t = performance.now();
    if (byHand || t - this.keptAt > 3000) this.keepPlace();
    this.firstUnsent ||= t;
    window.clearTimeout(this.placeTimer);
    // After a moment of quiet; a voice that never pauses: now and then.
    this.placeTimer = window.setTimeout(() => void this.sendPlace(), t - this.firstUnsent > 20000 ? 0 : 1500);
  }

  private placeBody(): PlaceBody & { progress: number; lastWordIndex: number; lastPage: number | null } {
    const { book, first, last } = this.state;
    const { position } = this.place;
    if (!book) return { progress: 0, lastWordIndex: position, lastPage: null };
    const t = book.timeline;
    const final = positionAt(t, t.total - 1);
    const done = position >= final || (last >= final && position >= first && position <= last);
    const { part, word } = book.locate(position);
    const label = pageLabelAt(t, book.pages, position);
    return {
      progress: done ? 1 : Math.max(0, fractionOf(t, position)),
      lastWordIndex: book.kind === "epub" ? word : position,
      lastPage: book.kind === "epub" ? part : /^\d+$/.test(label) ? Number(label) : null,
    };
  }

  private kept: SavedPlace | null = null;
  private keepPlace() {
    const { position, at, unsent, heard } = this.place;
    const { book } = this.state;
    if (!at) return;
    if (book) this.kept = { id: this.id, kind: book.kind, position, at, unsent, heard, chapter: book.hasChapters ? book.chapterTitle(position) : "", body: this.placeBody() };
    // Closed while the last place was on its way: the answer is about that one.
    else if (this.kept?.at === at) this.kept = { ...this.kept, unsent, heard };
    else return;
    this.keptAt = performance.now();
    rememberPlace(this.kept);
  }

  private kind(): "text" | "epub" {
    return this.state.book?.kind ?? (this.state.doc?.type === "epub" ? "epub" : "text");
  }

  /** Where does the server think the person is? On opening and on every return. */
  private async askPlace(): Promise<void> {
    const { signal } = this.life;
    let session;
    try {
      session = await getProgress(this.id, signal);
      // (an EPUB's place is a chapter and a word: the kind has to be known)
      if (!this.state.doc && !this.state.book) this.set({ doc: await this.askDocument() });
    } catch (e) {
      if (signal.aborted || (e instanceof ApiError && e.status === 404)) return;
      // Not "never opened" but unknown: nothing is sent, and we ask again.
      window.setTimeout(() => !signal.aborted && !this.answered && void this.askPlace(), Math.min(60000, 2000 * 2 ** this.placeFails++));
      return;
    }
    if (signal.aborted) return;
    this.placeFails = 0;
    this.lastReadAt ??= session?.lastOpenedAt ?? null;
    const server = placeFromSession(session, this.kind(), packPosition);
    this.answered = true;
    this.place = placeKnown(this.place, server);
    if (!this.place.go) this.dropNearBack();
    this.adopt();
  }

  /** A few lines away is no other place to go back to. */
  private dropNearBack(book = this.state.book) {
    const { back, position } = this.place;
    if (book && back !== null && apart(book, back, position) <= 300) this.place = { ...this.place, back: null };
  }

  /** The place object may want the page somewhere else now (another device read on). */
  private adopt() {
    const { book, voice } = this.state;
    this.set({ back: this.place.back });
    if (!this.place.go) {
      if (this.place.unsent) void this.sendPlace();
      return;
    }
    this.place = placeShown(this.place);
    if (!book) return;
    this.set({ position: this.place.position, finished: false });
    if (voice.on) this.stopVoice();
    const { part, word } = book.locate(this.place.position);
    this.tell({ type: "go", chapter: part, word, reason: "open" });
    this.keepPlace();
    if (this.place.back !== null) announce(`Moved to page ${pageLabelAt(book.timeline, book.pages, this.place.position)}, where you stopped on another device.`);
  }

  private async sendPlace(exiting = false) {
    window.clearTimeout(this.placeTimer);
    this.firstUnsent = 0;
    this.active(false);
    // askPlace goes on asking, and sends when it knows; without the text
    // nobody can say how far through it the place is (openBook sends then).
    if (!this.answered || !this.state.book) return;
    const sent = placeToSend(this.place);
    if (!sent) return;
    const body: PlaceBody = { ...(sent.at ? { ...this.placeBody(), at: sent.at } : {}), ...(sent.seconds ? { timeSpentSec: Math.min(600, sent.seconds) } : {}) };
    if (exiting) {
      saveProgressOnExit(this.id, body);
      return;
    }
    const { signal } = this.life;
    try {
      const answer = await saveProgress(this.id, body);
      this.placeFails = 0;
      this.place = placeSent(this.place, sent, placeFromSession(answer, this.kind(), packPosition));
      this.keepPlace();
      if (signal.aborted) return;
      if (this.place.go) this.adopt();
    } catch {
      // It is kept on this device. When the server is there again it is asked
      // first: somebody may have read on elsewhere meanwhile. askPlace sends then.
      this.answered = false;
      if (!signal.aborted) window.setTimeout(() => !signal.aborted && !this.answered && void this.askPlace(), Math.min(120000, 5000 * 2 ** this.placeFails++));
    }
  }

  /** Something was read: count the seconds since the last sign of it. */
  private active(sign = true) {
    const t = performance.now();
    const reading = !document.hidden || this.state.voice.playing;
    if (reading && this.state.book) this.place = placeRead(this.place, Math.min(IDLE_READER_S, (t - this.lastActive) / 1000));
    if (sign || reading) this.lastActive = t;
  }

  private leaving(exiting: boolean) {
    this.draft?.();
    if (!this.state.book) return;
    this.keepPlace();
    void this.sendPlace(exiting);
    this.marks.flush(exiting);
  }

  private returned() {
    this.lastActive = performance.now();
    if (document.hidden) return;
    void this.askPlace();
    void this.marks.sync();
    if (this.state.phase === "problem" && this.state.problem?.kind === "offline") this.retry();
    else if (this.state.offline) void this.check();
  }

  // ---- controls around the page ---------------------------------------------------------------------

  /** The wide layout keeps its bars; the page isn't shrunk. */
  private wide = false;
  setWide(wide: boolean) {
    if (wide === this.wide) return;
    this.wide = wide;
    if (wide && this.state.skim) this.setSkim(false);
  }

  setSkim(on: boolean) {
    this.set({ skim: on, selection: null, ...(on ? {} : { panel: null }) });
    this.sendSkim();
  }
  setSkimBars(top: number, bottom: number) {
    this.skimBars = { top, bottom };
    if (this.state.skim) this.sendSkim();
  }
  private sendSkim() {
    this.tell({ type: "skim", on: this.state.skim, ...this.skimBars });
  }
  toggleBars() {
    if (this.wide) this.set({ bars: !this.state.bars, panel: null });
    else this.setSkim(!this.state.skim);
  }

  open(panel: PanelName) {
    if (panel !== "note") this.tell({ type: "clear" });
    this.set({ panel, ...(panel === "note" ? {} : { selection: null }) });
    if (panel === "recap") void this.catchUp();
  }
  close() {
    this.set({ panel: null });
  }
  toggle(panel: PanelName) {
    if (this.state.panel === panel) this.close();
    else this.open(panel);
  }

  focusPage() {
    this.tell({ type: "focus" });
  }

  say(text: string, undo: (() => void) | null = null) {
    window.clearTimeout(this.toastTimer);
    this.set({ toast: { id: ++this.toastId, text, undo } });
    announce(undo ? `${text} Undo is available.` : text);
    this.toastTimer = window.setTimeout(() => this.set({ toast: null }), 6000);
  }
  /** Keep the message while the pointer or the focus is on it. */
  holdToast(on: boolean) {
    window.clearTimeout(this.toastTimer);
    if (!on) this.toastTimer = window.setTimeout(() => this.set({ toast: null }), 3000);
  }
  undo() {
    const { toast } = this.state;
    window.clearTimeout(this.toastTimer);
    this.set({ toast: null });
    toast?.undo?.();
  }

  private finish() {
    this.set({ finished: true, skim: false, selection: null });
    this.sendSkim();
    const { book } = this.state;
    if (!book) return;
    const final = positionAt(book.timeline, book.timeline.total - 1);
    this.place = placeMoved(this.place, final, nowIso(), "turn");
    this.moved(true);
    announce(`You finished “${book.title}”.`);
  }

  readAgain() {
    this.set({ finished: false });
    this.edge("first");
    this.dropBack(); // nobody means to go back to the end
  }

  // ---- bookmarks, highlights, notes ---------------------------------------------------------------------

  private excerpt = (start: number, end: number) => this.state.book?.excerpt(start, end) ?? "";
  private label = (position: number) => {
    const { book } = this.state;
    return book ? pageLabelAt(book.timeline, book.pages, position) : null;
  };

  private paintMarks() {
    const { book, marks } = this.state;
    if (!book) return;
    const items: object[] = [];
    for (const a of marks) {
      if (a.kind !== "highlight") continue;
      const from = book.locate(a.wordStart);
      const to = book.locate(a.wordEnd);
      // One from an older app can run over the end of a part.
      for (let c = from.part; c <= to.part; c++) {
        items.push({ id: a.id, chapter: c, start: c === from.part ? from.word : 0, end: c === to.part ? to.word : 1e9, color: a.color, note: !!a.note && c === to.part });
      }
    }
    this.tell({ type: "marks", items });
    this.ribbon();
  }

  private ribbon() {
    this.tell({ type: "ribbon", on: this.bookmarked });
  }
  get bookmarked() {
    const { marks, first, last } = this.state;
    return bookmarksIn(marks, first, last).length > 0;
  }

  bookmark() {
    const { first, last, book } = this.state;
    if (!book) return;
    const before = this.marks.all;
    const r = toggleBookmark(before, { id: uuid(), start: first, end: last, excerpt: this.excerpt(first, Math.min(last, first + 11)), page: this.label(first) }, nowIso());
    this.marks.change(r.items);
    if (r.added) announce("Bookmark added.");
    else this.say("Bookmark removed.", () => this.restore(before, r.items));
  }

  /** Put back what an Undo is about: the same items, newer than their deletion. */
  private restore(before: Annotation[], after: Annotation[]) {
    const lost = new Map(before.filter((a) => !a.deletedAt).map((a) => [a.id, a]));
    const gone = new Set(after.filter((a) => a.deletedAt && lost.has(a.id)).map((a) => a.id));
    const at = nowIso();
    this.marks.change(
      sortAnnotations(this.marks.all.map((a) => (gone.has(a.id) && a.deletedAt ? { ...(lost.get(a.id) as Annotation), updatedAt: laterStamp(at, a.updatedAt), deletedAt: null } : a))),
    );
    announce("Restored.");
  }

  /** Colour the selection, or give the open highlight another colour. */
  highlight(color: HighlightColour) {
    const s = this.state.selection;
    if (!s) return;
    if (s.mark) {
      this.marks.change(editAnnotation(this.marks.all, s.mark, { color }, nowIso()));
      this.set({ selection: null });
      return;
    }
    this.addMark(s, color);
    this.tell({ type: "clear" });
    this.set({ selection: null });
  }

  private addMark(s: Selection, color: HighlightColour): string {
    const r = addHighlight(this.marks.all, { id: uuid(), wordStart: s.start, wordEnd: s.end, color, page: this.label(s.start) }, nowIso(), (a, b) => this.excerpt(a, b) || s.text);
    this.marks.change(r.items);
    announce("Highlighted.");
    return r.id;
  }

  /** The note of a highlight; on a fresh selection it makes the highlight first. */
  editNote() {
    const s = this.state.selection;
    if (!s) return;
    const mark = s.mark ?? this.addMark(s, "yellow");
    const a = this.marks.all.find((x) => x.id === mark);
    this.tell({ type: "clear" });
    this.set({ selection: { ...s, mark, text: a?.excerpt ?? s.text }, panel: "note" });
  }
  openNote(id: string) {
    const a = this.state.marks.find((x) => x.id === id);
    if (a) this.set({ selection: { start: a.wordStart, end: a.wordEnd, text: a.excerpt, box: null, mark: id }, panel: "note" });
  }
  private draft: (() => void) | null = null;
  /** A note is being typed: `save` writes it down before this page goes. Answers the end of it, which saves too. */
  typing(save: () => void): () => void {
    this.draft = save;
    return () => {
      save();
      if (this.draft === save) this.draft = null;
    };
  }
  saveNote(id: string, note: string) {
    const a = this.marks.all.find((x) => x.id === id);
    if (a && !a.deletedAt && a.note !== note.trim()) this.marks.change(editAnnotation(this.marks.all, id, { note }, nowIso()));
  }

  remove(id: string) {
    const before = this.marks.all;
    const a = before.find((x) => x.id === id);
    if (!a) return;
    const after = deleteAnnotation(before, id, nowIso());
    this.marks.change(after);
    this.set({ selection: null, ...(this.state.panel === "note" ? { panel: null } : {}) });
    this.say(a.kind === "bookmark" ? "Bookmark removed." : a.note ? "Highlight and note removed." : "Highlight removed.", () => this.restore(before, after));
  }

  dropSelection() {
    this.tell({ type: "clear" });
    this.set({ selection: null });
  }

  async copySelection() {
    const s = this.state.selection;
    if (!s) return;
    try {
      await navigator.clipboard.writeText(s.text);
      this.say("Copied.");
    } catch {
      this.say("Copying didn’t work in this browser.");
    }
    this.dropSelection();
  }

  notesMarkdown(): string {
    const { book, marks } = this.state;
    return book ? annotationsMarkdown({ title: book.title, author: book.author }, marks, (a) => book.chapterTitle(a.wordStart)) : "";
  }

  // ---- search, sources --------------------------------------------------------------------------------------

  async find(query: string) {
    const { book } = this.state;
    this.searching?.abort();
    const ctrl = new AbortController();
    this.searching = ctrl;
    const q = query.trim();
    if (!book || !q) {
      this.set({ search: { ...START.search, query } });
      return;
    }
    this.set({ search: { query, busy: true, hits: this.state.search.hits, more: false, error: null, at: -1 } });
    try {
      const r = await book.search(q, ctrl.signal);
      if (ctrl.signal.aborted) return;
      this.set({ search: { query, busy: false, hits: r.hits, more: r.more, error: null, at: -1 } });
      announce(r.hits.length === 0 ? "Nothing found." : `${r.hits.length}${r.more ? " or more" : ""} results.`);
    } catch (e) {
      if (ctrl.signal.aborted) return;
      const gone = e instanceof ApiError && e.offline;
      this.set({ search: { query, busy: false, hits: null, more: false, at: -1, error: gone ? "Searching a book needs a connection." : errorText(e) } });
    }
  }

  openHit(i: number) {
    const hit = this.state.search.hits?.[i];
    if (!hit) return;
    this.set({ search: { ...this.state.search, at: i } });
    this.go(hit.start, { flash: [hit.start, hit.end] });
  }

  /** One of Ask's or Study's sources: go to the passage and flash it; at least to its page. */
  async cite(c: Citation): Promise<boolean> {
    const { book } = this.state;
    if (!book) return false;
    const hit = c.excerpt ? await book.find(c.excerpt).catch(() => null) : null;
    if (hit) this.go(hit.start, { flash: [hit.start, hit.end] });
    else if (book.kind === "epub" || typeof c.page !== "number" || !this.goToPage(String(c.page))) return false;
    return true;
  }

  // ---- catch me up ------------------------------------------------------------------------------------------------

  private async catchUp() {
    const { book } = this.state;
    if (!book) return;
    this.set({ offerRecap: false, recap: { busy: true, recap: null, local: null, note: null } });
    const { part, word } = book.locate(this.place.position);
    const { signal } = this.life;
    try {
      const recap = await getRecap(this.id, { chapter: book.kind === "epub" ? part : 0, word: book.kind === "epub" ? word : this.place.position }, signal);
      this.set({ recap: { busy: false, recap, local: null, note: null } });
      announce("The recap is ready.");
    } catch (e) {
      if (signal.aborted) return;
      const status = e instanceof ApiError ? e.status : -1;
      const note =
        status === 422
          ? "There is too little before this page for a recap."
          : status === 0
            ? "A recap needs a connection. Here is the last thing before this page."
            : `The recap didn’t work this time. ${errorText(e)}`;
      this.set({ recap: { busy: false, recap: null, local: this.lastWords(), note } });
    }
  }

  dismissRecap() {
    this.set({ offerRecap: false });
  }

  /** The three sentences before the place, and the highlights made last. */
  private lastWords(): RecapNow["local"] {
    const { book, marks } = this.state;
    const s = book?.stream(this.place.position);
    if (!s) return null;
    const at = Math.max(0, this.place.position - s.start);
    let from = at;
    for (let i = 0; i < 3; i++) from = sentenceBefore(s.sentenceEnd, Math.max(0, from - 1));
    const text = at > 0 ? s.words.slice(from, at).join(" ") : "";
    const latest = marks.filter((a) => a.kind === "highlight" && a.wordStart < this.place.position).sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : -1));
    return { text, marks: latest.slice(0, 3) };
  }

  // ---- original pages ----------------------------------------------------------------------------------------------------

  /** The number of page pictures, 0 when the document has none. */
  get originals(): number {
    const { doc } = this.state;
    return doc && PAGE_KINDS.includes(String(doc.type)) ? (doc.pageCount ?? 0) : 0;
  }

  /** The original page the place is on. */
  private pageHere(): number {
    const n = parseInt(this.label(this.place.position) ?? "", 10);
    return Number.isFinite(n) && this.state.book?.pages.real ? n : 1;
  }

  /** Looking at the pages never moves the reading place. */
  showOriginal(n: number = this.pageHere()) {
    if (!this.originals) return;
    const to = Math.min(this.originals, Math.max(1, n));
    if (to === this.state.original) return;
    if (this.state.original === null) {
      this.engine.pause();
      this.set({ skim: false, selection: null });
      this.sendSkim();
    } else announce(`Page ${to}`);
    this.set({ original: to, panel: null });
  }
  /** Is this original page the one the reading place is on? */
  isOnOriginal(n: number): boolean {
    return n === this.pageHere();
  }
  hideOriginal() {
    this.set({ original: null });
  }
  /** Read the text of the original page in view. */
  readOriginal() {
    const { original, book } = this.state;
    if (original === null) return;
    const to = book ? positionOfPage(book.timeline, book.pages, String(original)) : null;
    if (to === null || original === this.pageHere()) this.hideOriginal();
    else this.go(to);
  }

  async originalUrl(n: number, fresh = false): Promise<string> {
    return pageImageUrl(this.id, n, await ticketFor(this.id, fresh));
  }

  // ---- the voice -------------------------------------------------------------------------------------------------------------

  private voiceSettings(ms: number) {
    window.clearTimeout(this.settingsTimer);
    const apply = () => {
      const { book } = this.state;
      const { voices, wordsPerMinute, pitch } = prefsStore.get();
      const lang = book?.lang ?? "en";
      this.engine.setSettings({ voiceURI: voiceFor(lang, voices, voicesStore.get()), wordsPerMinute, pitch, lang });
    };
    // A slider that is being dragged settles first.
    if (ms) this.settingsTimer = window.setTimeout(apply, ms);
    else apply();
  }

  /** Read aloud: from here, from the selection, from where the voice was if that is on this page, else from the first word on it. */
  listen(from?: number) {
    const { book, voiceAt, first, last, selection, original, finished } = this.state;
    if (!book) return;
    let at = from ?? selection?.start ?? (voiceAt !== null && voiceAt >= first && voiceAt <= last ? voiceAt : null);
    if (original !== null) {
      const to = positionOfPage(book.timeline, book.pages, String(original));
      if (to !== null && original !== this.pageHere()) at = to;
      this.say(`Reading aloud works in flowing text. Switched over at page ${original}.`);
      this.set({ original: null });
      if (at !== null) this.go(at);
    }
    // (the place itself when it is on this page: a chapter can start half way down)
    if (at === null) at = this.place.position >= first && this.place.position <= last ? this.place.position : first;
    if (finished) at = positionAt(book.timeline, 0);
    this.tell({ type: "clear" });
    this.set({ selection: null, finished: false });
    this.playFrom(at);
  }

  toggleListen() {
    const { voice } = this.state;
    if (voice.playing || voice.loading) this.pause();
    else this.listen();
  }

  pause() {
    this.carry += 1;
    this.setVoice({ loading: false });
    this.engine.pause();
  }

  /** Close the voice: its bar and its mark on the page go. */
  stopVoice() {
    this.carry += 1;
    window.clearTimeout(this.sleepTimer);
    this.engine.stop("idle");
    this.set({ voice: CLOSED_VOICE, voiceAt: null, ...(["speed", "sleep", "voice"].includes(this.state.panel ?? "") ? { panel: null } : {}) });
    this.tell({ type: "hush" });
    this.keepPlace();
  }

  private playFrom(position: number) {
    const { book } = this.state;
    if (!book) return;
    this.voiceSettings(0);
    this.setVoice({ on: true, away: false, message: null });
    const s = book.stream(position);
    if (s) {
      this.speakIn(s, position);
      return;
    }
    // A chapter nobody has counted yet.
    const turn = ++this.carry;
    this.engine.pause();
    this.setVoice({ loading: true });
    this.set({ voiceAt: position });
    book.loadStream(position).then(
      (loaded) => turn === this.carry && this.speakIn(loaded, position),
      (e) => turn === this.carry && this.setVoice({ loading: false, message: e instanceof ApiError && e.offline ? "This chapter isn’t on this device yet. Connect to hear it." : errorText(e) }),
    );
  }

  private speakIn(s: Stream, position: number) {
    this.carry += 1;
    this.setVoice({ loading: false });
    this.stream = s;
    // Nothing to say in this chapter (a cover, a blank page): the next one.
    const at = position - s.start;
    if (!s.speech.slice(at).some(Boolean)) {
      void this.goOn(position);
      return;
    }
    this.engine.setStream(s);
    this.engine.setLimit(this.chapterLimit(position));
    this.engine.play(at);
    this.countAhead(position);
  }

  /** The next chapter's words, before they are needed. */
  private countAhead(position: number) {
    const { book } = this.state;
    if (!(book instanceof EpubBook)) return;
    const next = book.locate(position).part + 1;
    if (next >= book.parts) return;
    window.setTimeout(() => {
      if (this.state.book === book && this.state.voice.on) book.loadStream(packPosition(next, 0)).catch(() => undefined);
    }, 2500);
  }

  /** The end of a book's chapter: into the next one that has words. */
  private async goOn(position: number) {
    const { book, voice } = this.state;
    if (!book) return;
    const { part } = book.locate(position);
    if (book.kind === "text" || part + 1 >= book.parts) {
      this.finish();
      this.stopVoice();
      return;
    }
    if (voice.sleep?.kind === "chapter") {
      this.asleep(packPosition(part + 1, 0));
      return;
    }
    const turn = ++this.carry;
    this.setVoice({ loading: true });
    for (let next = part + 1; next < book.parts; next++) {
      let s = book.stream(packPosition(next, 0));
      if (!s) {
        try {
          s = await book.loadStream(packPosition(next, 0));
        } catch (e) {
          if (turn !== this.carry) return;
          this.set({ voiceAt: packPosition(next, 0) });
          this.setVoice({ loading: false, message: e instanceof ApiError && e.offline ? "The next chapter isn’t on this device yet. Connect to go on." : errorText(e) });
          return;
        }
      }
      if (turn !== this.carry) return;
      if (s.speech.some(Boolean)) {
        this.setVoice({ loading: false });
        this.stream = s;
        this.engine.goOnWith(s);
        this.countAhead(s.start);
        return;
      }
    }
    this.finish();
    this.stopVoice();
  }

  private spoke(i: number) {
    const s = this.stream;
    const { book, voice, first, last } = this.state;
    if (!s || !book) return;
    const position = s.start + i;
    this.place = placeMoved(this.place, position, nowIso(), "voice");
    if (voice.playing) this.active();
    this.set({ voiceAt: position });
    if (voice.away && position >= first && position <= last) this.setVoice({ away: false });
    this.point();
    this.moved(false);
  }

  /** Show on the page where the voice is. */
  private point() {
    const { book, voice, voiceAt, first, last } = this.state;
    const s = this.stream;
    if (!book || !s || voiceAt === null || !voice.on) return;
    const { part, word } = book.locate(voiceAt);
    const from = book.position(part, 0) - s.start;
    const [a, b] = sentenceAt(s.sentenceEnd, voiceAt - s.start);
    const follow = readerSettingsStore.get().follow && !voice.away;
    this.tell({ type: "speak", chapter: part, word, sentence: [a - from, b - from], playing: voice.playing, follow });
    if (!follow && voice.playing && !voice.away && (voiceAt < first || voiceAt > last)) this.setVoice({ away: true });
  }

  /** The highlight setting changed: draw the word again. */
  repaintVoice() {
    this.point();
  }

  /** Say "equation" or nothing: the words the voice gets are made anew. */
  sayEquations(on: boolean) {
    const { book, voice, voiceAt } = this.state;
    if (!book) return;
    book.sayEquations(on);
    this.stream = null;
    if (voice.playing && voiceAt !== null) this.playFrom(voiceAt);
  }

  private voiceState(s: PlayState, message?: string) {
    const was = this.state.voice.playing;
    const playing = s === "playing";
    if (s === "idle" && !this.state.voice.on) return;
    this.setVoice({ playing, message: s === "error" ? (message ?? null) : null });
    if (s === "error" && message) announce(message);
    if (was !== playing) this.point();
    if (was && !playing) {
      this.active(false);
      this.keepPlace();
      void this.sendPlace();
    }
  }

  private voiceEnded(why: "end" | "limit") {
    const { voiceAt, book } = this.state;
    if (voiceAt === null || !book) return;
    if (why === "end") void this.goOn(voiceAt);
    else this.asleep(Math.min(voiceAt + 1, positionAt(book.timeline, book.timeline.total - 1)));
  }

  backToVoice() {
    const { voiceAt, book } = this.state;
    if (voiceAt === null || !book) return;
    this.setVoice({ away: false });
    const { part, word } = book.locate(voiceAt);
    this.tell({ type: "go", chapter: part, word, reason: "voice" });
    this.point();
  }

  sentence(dir: 1 | -1) {
    this.step(dir, sentenceBefore, sentenceAfter, (s) => s.sentenceEnd);
  }
  paragraph(dir: 1 | -1) {
    this.step(dir, paragraphBefore, paragraphAfter, (s) => s.paraOf);
  }
  private step<T>(dir: 1 | -1, before: (list: T, i: number) => number, after: (list: T, i: number) => number, list: (s: Stream) => T) {
    const { voice, voiceAt, book } = this.state;
    const s = this.stream;
    if (!voice.on || !s || voiceAt === null || !book) return;
    const i = voiceAt - s.start;
    const to = (dir < 0 ? before : after)(list(s), i);
    // At either end of a chapter: over into the next one.
    if (to === i || (dir < 0 && i === 0)) {
      const { part } = book.locate(voiceAt);
      if (book.kind === "epub" && part + dir >= 0 && part + dir < book.parts) this.seek(packPosition(part + dir, 0));
      return;
    }
    this.seek(s.start + to);
  }
  /** The sentence at the reading place, with the next ones while it is too short to say anything alone ("Fig. 3."). */
  sentenceHere(): string {
    const { book } = this.state;
    const s = book?.stream(this.place.position);
    if (!s || !s.words.length) return "";
    const [from, first] = sentenceAt(s.sentenceEnd, Math.max(0, this.place.position - s.start));
    let to = first;
    while (to - from < 6 && to + 1 < s.words.length) to = sentenceAt(s.sentenceEnd, to + 1)[1];
    return s.words
      .slice(from, Math.min(to + 1, from + 80))
      .filter((w) => w !== "[image]" && w !== "[equation]")
      .join(" ");
  }

  /** Move the voice: it goes on from there, or waits there if it is paused. */
  private seek(position: number) {
    const { voice, first, last } = this.state;
    if (voice.playing || voice.loading) {
      this.playFrom(position);
      return;
    }
    this.setVoice({ away: false });
    this.set({ voiceAt: position });
    this.place = placeMoved(this.place, position, nowIso(), "voice");
    this.point();
    if (position < first || position > last) this.backToVoice();
    this.moved(true);
  }

  // ---- the sleep timer ---------------------------------------------------------------------------------------------------------

  setSleep(kind: "time" | "chapter" | null, minutes = 0) {
    window.clearTimeout(this.sleepTimer);
    const sleep: Sleep | null = kind ? { kind, minutes, until: Date.now() + minutes * 60000 } : null;
    this.setVoice({ sleep });
    const { voiceAt } = this.state;
    this.engine.setLimit(voiceAt === null ? null : this.chapterLimit(voiceAt));
    if (kind === "time") this.sleepTimer = window.setTimeout(() => this.sleepy(), minutes * 60000);
    announce(!sleep ? "Sleep timer off." : kind === "chapter" ? "Reading stops at the end of this chapter." : `Reading stops in ${minutes} minutes.`);
  }

  /** Time is up: to the end of this sentence, then quiet. */
  private sleepy() {
    const { voice, voiceAt } = this.state;
    if (voice.playing && this.stream && voiceAt !== null) this.engine.setLimit(sentenceAt(this.stream.sentenceEnd, voiceAt - this.stream.start)[1] + 1);
    else this.setVoice({ sleep: null });
  }

  /** Where "end of chapter" is in the words being read, when that is what the timer says. */
  private chapterLimit(position: number): number | null {
    const { book, voice } = this.state;
    if (voice.sleep?.kind !== "chapter" || book?.kind !== "text") return null;
    const t = book.timeline;
    const next = chapterOf(t, position) + 1;
    return next < t.starts.length ? t.starts[next] : null;
  }

  private asleep(next: number) {
    window.clearTimeout(this.sleepTimer);
    this.set({ voiceAt: next });
    this.setVoice({ sleep: null, playing: false, loading: false });
    this.place = placeMoved(this.place, next, nowIso(), "voice");
    this.moved(true);
    this.say("The sleep timer stopped the voice.");
  }

  // ---- keys --------------------------------------------------------------------------------------------------------------------------

  /** A key, from the window or from inside the page. true when it was used. */
  key(key: string, shift: boolean): boolean {
    const s = this.state;
    const letters = prefsStore.get().shortcuts;
    if (key === "Escape") return this.escape();
    if (!s.book && s.original === null) return false;
    const rtl = s.book?.rtl ? -1 : 1;
    switch (key) {
      case "ArrowRight":
      case "ArrowLeft": {
        const dir = ((key === "ArrowRight" ? 1 : -1) * rtl) as 1 | -1;
        if (shift) this.sentence(dir);
        else this.turn(dir);
        return true;
      }
      case "PageDown":
      case "PageUp":
        this.turn(key === "PageDown" ? 1 : -1);
        return true;
      case "Home":
      case "End":
        if (s.original !== null) this.showOriginal(key === "Home" ? 1 : this.originals);
        else this.edge(key === "Home" ? "first" : "last");
        return true;
      case "ArrowUp":
      case "ArrowDown": {
        const dir = key === "ArrowDown" ? 1 : -1;
        if (shift) this.paragraph(dir);
        else if (readerSettingsStore.get().ruler) this.tell({ type: "line", by: dir });
        else return false;
        return true;
      }
      case "Enter":
        if (this.wide ? s.bars : s.skim) return false;
        this.toggleBars();
        return true;
      default:
    }
    if (!letters || shift) return false;
    switch (key.toLowerCase()) {
      case " ":
        this.toggleListen();
        return true;
      case "b":
        if (s.original === null) this.bookmark();
        return true;
      case "/":
        this.open("search");
        return true;
      case "t":
        this.toggle("contents");
        return true;
      case "d":
        this.toggle("display");
        return true;
      case "s":
        this.toggle("study");
        return true;
      case "f":
        this.toggleBars();
        return true;
      case "r": {
        const on = !readerSettingsStore.get().ruler;
        setReaderSettings({ ruler: on });
        announce(on ? "Reading ruler on." : "Reading ruler off.");
        return true;
      }
      default:
        return false;
    }
  }

  private escape(): boolean {
    const s = this.state;
    if (s.selection && !s.panel) this.dropSelection();
    else if (s.panel) this.close();
    else if (s.finished) this.set({ finished: false });
    else if (s.original !== null) this.hideOriginal();
    else if (s.skim) this.setSkim(false);
    else return false;
    return true;
  }

  /** Whether a saved copy is kept here at all (About this document says so). */
  get keeps() {
    return offlineOn();
  }
}

// ---- helpers ------------------------------------------------------------------------------------------------------------------------------

interface PageNow {
  chapter: number;
  first: number;
  last: number;
  atStart: boolean;
  atEnd: boolean;
  reason: "open" | "turn" | "go" | "voice" | "link" | "scroll" | "layout";
}
interface Tap {
  chapter: number;
  word: number;
  x: number;
  mouse: boolean;
  /** Two quick ones on a word, while the voice is open. */
  double?: boolean;
}
interface Selected {
  chapter: number;
  start: number;
  end: number;
  text: string;
  box: Box | null;
  done: boolean;
  none?: boolean;
}

/** A position this book has: processed again, a document may be shorter. (A page without words, like a cover, is a place too.) */
function within(book: Book, position: number): number {
  if (book.kind === "text") return Math.min(Math.max(0, position), Math.max(0, book.timeline.total - 1));
  const { part, word } = book.locate(position);
  return book.position(part, word);
}

/** As many words away is still about the same place. */
const NEAR = 300;
/** How many words lie between two positions. */
const apart = (book: Book, a: number, b: number) => Math.abs(offsetOf(book.timeline, a) - offsetOf(book.timeline, b));

interface MathKit {
  css: string;
  render: (tex: string, display: boolean) => string | null;
}
let mathKitOnce: Promise<MathKit> | null = null;
let mathHere: MathKit | null = null;

/** KaTeX, for the first document that has an equation. */
function mathKit(): Promise<MathKit> {
  mathKitOnce ??= (async () => {
    type Katex = { renderToString(tex: string, o: object): string };
    const w = window as unknown as { katex?: Katex };
    const script = new Promise<void>((ok, no) => {
      if (w.katex) return ok();
      const el = document.createElement("script");
      el.src = withBase("/reader/math.js");
      el.onload = () => ok();
      el.onerror = () => no(new Error("math.js"));
      document.head.appendChild(el);
    });
    const css = fetch(withBase("/reader/math.css")).then((r) => (r.ok ? r.text() : Promise.reject(new Error(String(r.status)))));
    await script;
    const text = await css;
    mathHere = {
      css: text,
      render: (tex: string, display: boolean) => {
        try {
          return (w.katex as Katex).renderToString(tex, { displayMode: display, throwOnError: true, strict: "ignore", trust: false, maxSize: 20, maxExpand: 300, output: "htmlAndMathml" });
        } catch {
          return null; // the plain characters stay
        }
      },
    };
    return mathHere;
  })();
  mathKitOnce.catch(() => {
    mathKitOnce = null;
  });
  return mathKitOnce;
}
