// The reader of one document: everything that isn't drawing. It owns the book,
// the reading page (components/reader/ReaderPage), the place, the voice,
// bookmarks and highlights, search, and what is open around the page. Components
// read slices of `state` (useReader.js) and call its methods; a spoken word or a
// turned page re-renders only what shows it.
//
// The rules are docs/READER-UX.md; the place's own are in reader-core/place.js.
//
// It outlives the screen: the voice reads on while another page of the app is
// open or the screen is off. Android runs no timers then and hands the web view
// nothing, so what has to happen anyway (the next chapter, the sleep timer,
// sending the place) hangs on the voice's own events.
import { AppState, Linking } from "react-native";

import { hapticTick } from "../components/motion/haptics";
import Toast from "../components/toast";
import {
  addHighlight,
  annotationsMarkdown,
  bookmarksIn,
  chapterOf,
  deleteAnnotation,
  editAnnotation,
  fractionOf,
  laterStamp,
  offerRecap,
  offsetOf,
  packPosition,
  pageLabelAt,
  positionAt,
  positionOfPage,
  reanchor,
  sortAnnotations,
  toggleBookmark,
} from "../reader-core/index";
import { openPlace, placeBackDone, placeFromSession, placeKnown, placeMoved, placeRead, placeSent, placeShown, placeToSend } from "../reader-core/place";
import { paragraphAfter, paragraphBefore, sentenceAfter, sentenceAt, sentenceBefore } from "../reader-core/text";
import { announce } from "../services/announce";
import { askReaderQuestion, getDocument, getManifest, getProgress, getRecap, getText, pageImageUrl, reingestDocument, saveProgress, ticketFor } from "../services/network";
import { ReadAloud } from "../services/tts";
import { appStore } from "../store";
import { getApiStatus, subscribeApi } from "../store/ApiLink";
import { updateDocument } from "../store/slices/librarySlice";
import { addAnswer, setReader } from "../store/slices/readerSlice";
import { bookFrom } from "./books";
import { copyText, onKey, onVoiceCommand, setScreen, showVoice, watchKeys } from "./device";
import { keepOffline } from "./keep";
import { Marks } from "./marks";
import { savedDocument, savedManifest, savedPlace, savedText, savePlace, touchDocument } from "./offline";
import { samePerson } from "./person";
import { changeSettings, fontFor, pageLook, readerSettings } from "./settings";
import { failureWords, isPreparing } from "./words";

const CLOSED_VOICE = { on: false, playing: false, loading: false, message: null, away: false, sleep: null };
const NO_SEARCH = { query: "", busy: false, hits: null, more: false, error: null, at: -1 };
const START = {
  phase: "opening", // "opening" | "open" | "preparing" | "problem"
  problem: null, // { kind: "missing" | "offline" | "failed" | "error", text, detail }
  doc: null,
  book: null,
  offline: false, // shown from this phone's copy because the server can't be asked
  position: 0, // where the person (or the voice) is
  first: 0, // the words on the screen
  last: 0,
  atStart: true,
  atEnd: false,
  back: null, // "Back to page …"
  skim: false,
  panel: null,
  selection: null, // { start, end, text, box, mark }: words just selected, or a highlight that was tapped
  marks: [],
  voice: CLOSED_VOICE,
  voiceAt: null,
  original: null, // the original page in view; null = flowing text
  offerRecap: false,
  recap: { busy: false, recap: null, local: null, note: null },
  finished: false,
  search: NO_SEARCH,
  quote: "", // the passage a question is about
  asking: null, // the question on its way
  askError: null,
  pinching: null, // the type size while two fingers change it
  brightness: null, // 0…1, null = the phone's own
};

const POLL_MS = 3000;
/** Reading without touching anything still counts as reading for this long. */
const IDLE_READER_S = 180;
const PAGE_KINDS = ["pdf", "arxiv"];
const PITCH = { soft: 1.1, natural: 1, deep: 0.85 };
const RECAP_WORDS = 300;
/** Words of a chapter after which the next one is made ready for the voice. */
const LOOK_AHEAD = 20;

const nowIso = () => new Date().toISOString();
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const inFront = () => AppState.currentState !== "background";
const uuid = () =>
  globalThis.expo?.uuidv4?.() ?? "10000000-1000-4000-8000-100000000000".replace(/[018]/g, (c) => (Number(c) ^ ((Math.random() * 16) >> (Number(c) / 4))).toString(16));

/** A position this book has: processed again, a document may be shorter. (A page without words, like a cover, is a place too.) */
function within(book, position) {
  if (book.kind === "text") return Math.min(Math.max(0, position), Math.max(0, book.timeline.total - 1));
  const { part, word } = book.locate(position);
  return book.position(part, word);
}
/** How many words lie between two positions. */
const apart = (book, a, b) => Math.abs(offsetOf(book.timeline, a) - offsetOf(book.timeline, b));

let made = 0;

class ReaderSession {
  constructor(id) {
    this.id = id;
    this.n = made += 1; // a document opened again is another session
    this.same = samePerson();
    this.state = START;
    this.listeners = new Set();
    this.life = new AbortController();

    this.page = null; // (command) => void, once the page said hello
    this.shownBook = null;
    this.look = null; // { palette, skin, still, screenReader }
    this.styleKey = "";
    this.font = null; // the one the page has
    this.insets = { top: 24, bottom: 64 };
    this.skimBars = { top: 64, bottom: 150 };
    this.fixed = false; // the bars stay, the page isn't shrunk (a screen reader)
    this.seen = true; // the reader is the page of the app that is open

    this.place = openPlace({ device: null });
    this.placeReady = Promise.resolve();
    this.firstUnsent = 0;
    this.placeFails = 0;
    // The server has said once where the person was. Until then it is told
    // nothing: that would bury what it knows.
    this.answered = false;
    this.keptAt = 0;
    this.lastActive = Date.now();
    this.lastReadAt = null;

    this.marks = new Marks(id, (marks) => {
      this.set({ marks });
      this.paintMarks();
    });
    this.engine = new ReadAloud({
      onWord: (i) => this.spoke(i),
      onState: (s, why) => this.voiceState(s, why),
      onEnd: (why) => this.voiceEnded(why),
    });
    this.stream = null;
    this.carry = 0; // what the voice waits for; an older wait is dropped
    this.ahead = -1; // the chapter that is being made ready
    this.interrupted = false; // a phone call has the sound
    this.told = "null"; // what the notification says
    this.searching = null;
    this.stamp = null;
    this.timers = {};
    this.offs = [];
    this.opened = false;
    this.wish = {};
  }

  // ---- the store ------------------------------------------------------------------

  subscribe = (listener) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  set(patch) {
    const s = this.state;
    if (Object.keys(patch).every((k) => Object.is(s[k], patch[k]))) return;
    this.state = { ...s, ...patch };
    this.listeners.forEach((l) => l());
  }

  setVoice(patch) {
    const v = this.state.voice;
    if (Object.keys(patch).some((k) => !Object.is(v[k], patch[k]))) this.set({ voice: { ...v, ...patch } });
    this.showOnPhone();
  }

  tell(command) {
    this.page?.(command);
  }

  later(name, fn, ms) {
    clearTimeout(this.timers[name]);
    this.timers[name] = setTimeout(fn, ms);
  }
  drop(name) {
    clearTimeout(this.timers[name]);
  }

  // ---- life ---------------------------------------------------------------------------

  /** wish: { listen, ask }, for when it is open. */
  start(wish = {}) {
    this.wish = wish;
    appStore.dispatch(setReader({ docId: this.id, playing: false }));
    let { ui } = appStore.getState();
    let settings = readerSettings();
    let up = getApiStatus().state;
    const front = AppState.addEventListener("change", (s) => (s === "background" ? this.leaving() : s === "active" ? this.returned() : null));
    const evening = setInterval(() => this.restyle(), 5 * 60000); // the page follows it, a little at a time
    this.offs = [
      () => front.remove(),
      () => clearInterval(evening),
      subscribeApi(({ state }) => {
        const back = state === "ok" && up !== "ok";
        up = state;
        if (back) this.returned();
      }),
      appStore.subscribe(() => {
        const state = appStore.getState();
        if (state.ui !== ui) {
          const how = state.ui.speakEquations;
          const changed = how !== ui.speakEquations;
          ui = state.ui;
          if (changed) this.equationsChanged(how);
          // A speed that is being changed settles first.
          this.later("voice", () => this.voiceSettings(), 350);
        }
        const next = readerSettings(state);
        if (next !== settings) {
          const drawn = next.highlight !== settings.highlight || next.follow !== settings.follow;
          settings = next;
          this.restyle();
          this.keysNow();
          if (drawn) this.point();
        }
      }),
      onVoiceCommand((c) => this.command(c)),
      onKey((key, shift) => this.seen && this.key(key, shift)),
    ];
    this.load();
    return this;
  }

  /** The same document, opened again. */
  again(wish = {}) {
    if (this.state.phase !== "open") this.wish = { ...this.wish, ...wish };
    else if (wish.ask) this.open("ask");
    else if (wish.listen && !this.state.voice.playing) this.listen();
  }

  stop() {
    if (this.life.signal.aborted) return;
    if (open === this) open = null;
    this.leaving();
    this.life.abort();
    this.marks.stop();
    this.engine.stop();
    this.offs.forEach((off) => off());
    this.searching?.abort();
    for (const name of Object.keys(this.timers)) this.drop(name);
    this.page = null;
    showVoice(null);
    watchKeys({});
    setScreen({});
    appStore.dispatch(setReader({ docId: null, playing: false }));
  }

  /** The page is there (or there again): `send` takes its commands. */
  attach(send) {
    this.page = send;
    this.styleKey = "";
    this.font = null;
    this.shownBook = null;
    this.restyle();
    this.showBook();
  }
  /** Its process ended, or the screen closed. */
  detach() {
    this.page = null;
  }

  /** Is the reader what the person looks at? */
  setSeen(seen) {
    if (seen && !this.seen) this.lastActive = Date.now();
    this.seen = seen;
    if (!seen) this.keepPlace();
    this.keysNow();
    this.screenNow();
  }
  keysNow() {
    const volume = readerSettings().volumeKeys && !this.state.voice.playing;
    watchKeys({ volume: this.seen && volume, letters: this.seen });
  }
  screenNow() {
    setScreen(this.seen ? { brightness: this.state.brightness, awake: this.state.voice.playing } : {});
  }
  setBrightness(brightness) {
    this.set({ brightness });
    this.screenNow();
  }

  // ---- opening ----------------------------------------------------------------------------

  async load() {
    const { signal } = this.life;
    const [saved, place] = await Promise.all([savedDocument(this.id), savedPlace(this.id)]);
    if (signal.aborted) return;
    this.place = openPlace({ device: place });
    this.marks.load().then(async () => {
      if (signal.aborted) return;
      this.repair();
      await this.marks.sync();
      this.repair();
    });
    this.placeReady = this.askPlace();

    const known = appStore.getState().library.docs.find((d) => d.id === this.id) ?? saved?.doc ?? null;
    if (known) this.set({ doc: known });
    if (saved) {
      const content = saved.doc.type === "epub" ? { manifest: await savedManifest(this.id) } : { text: await savedText(this.id) };
      if (signal.aborted) return;
      const book = this.bookFrom(saved.doc, content);
      if (book) {
        this.stamp = saved.stamp;
        touchDocument(this.id);
        await this.openBook(book, known ?? saved.doc, this.place.known ? 0 : 1200);
        if (signal.aborted) return;
      }
    }
    // Known from the library list: its text can be on the way while the server
    // is asked how the document is now.
    const early = !this.state.book && known && known.type !== "epub" && !isPreparing(known) ? getText(this.id, signal) : null;
    early?.catch(() => {});
    await this.check(early);
  }

  bookFrom(doc, content) {
    return bookFrom(doc, this.id, content, appStore.getState().ui.speakEquations);
  }

  /** Ask the server for the document, open what there is, and look again while it is being prepared. */
  async check(early = null) {
    const { signal } = this.life;
    const later = () => !signal.aborted && this.later("poll", () => this.check(), POLL_MS);
    let doc;
    try {
      doc = { ...(await getDocument(this.id, signal)), id: this.id };
    } catch (e) {
      if (signal.aborted) return;
      if (this.state.book) {
        this.set({ offline: e.offline });
        if (isPreparing(this.state.doc)) later();
      } else this.trouble(e);
      return;
    }
    if (signal.aborted) return;
    if (isPreparing(this.state.doc) && doc.status === "ready") announce(`“${doc.title}” is ready.`);
    this.set({ doc, offline: false });

    const stamp = doc.ingestFinishedAt ?? null;
    const epub = doc.type === "epub";
    // An edited note, or a document processed again, has new text under its old id.
    if (!this.state.book || (!epub && doc.status === "ready" && stamp !== this.stamp)) {
      try {
        const content = epub ? { manifest: await getManifest(this.id, signal) } : { text: await (early ?? getText(this.id, signal)) };
        if (signal.aborted) return;
        const book = this.bookFrom(doc, content);
        if (book) {
          this.stamp = stamp;
          await this.openBook(book, doc, 2500);
          if (epub || doc.status === "ready") keepOffline({ id: this.id, doc, stamp, ...content }, signal);
        } else if (!isPreparing(doc)) {
          this.set({ phase: "problem", problem: { kind: "failed", text: "No readable text was found in this document.", detail: null } });
        }
      } catch (e) {
        if (signal.aborted) return;
        if (e.status === 409 && !this.state.book) {
          if (doc.status === "failed") {
            const { summary, detail } = failureWords(doc);
            this.set({ phase: "problem", problem: { kind: "failed", text: summary, detail } });
          } else this.set({ phase: "preparing" });
        } else if (!this.state.book) this.trouble(e);
      }
    } else if (epub) keepOffline({ id: this.id, doc, stamp, manifest: this.state.book.manifest }, signal);
    if (isPreparing(doc)) later();
  }

  trouble(e) {
    const problem =
      e.status === 404 || e.status === 400
        ? { kind: "missing", text: "This document isn’t in your library any more.", detail: null }
        : e.offline
          ? { kind: "offline", text: "This document isn’t on this device yet. Connect once to open it.", detail: null }
          : { kind: "error", text: `This document couldn’t be opened. ${e.message}`, detail: null };
    this.set({ phase: "problem", problem });
  }

  retry() {
    this.set({ phase: "opening", problem: null });
    this.askPlace();
    this.check();
  }

  async processAgain() {
    try {
      await reingestDocument(this.id);
      announce("Processing again.");
      this.set({ phase: "preparing", problem: null });
      this.later("poll", () => this.check(), 1200);
    } catch (e) {
      Toast.show({ type: "error", text1: e.message });
    }
  }

  /** A book is here: show it where the person was. Waits a moment for the server to say where that is. */
  async openBook(book, doc, patience) {
    if (patience) await Promise.race([this.placeReady, wait(patience)]);
    if (this.life.signal.aborted) return;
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
    if (this.place.unsent) this.sendPlace();
    if (again || this.opened) return;
    this.opened = true;
    this.set({ offerRecap: this.recapFits() && offerRecap({ lastReadAt: this.lastReadAt, now: nowIso(), fraction: fractionOf(book.timeline, position) }) });
    const { ask, listen } = this.wish;
    this.wish = {};
    if (ask) this.open("ask");
    else if (listen) this.listen();
  }

  showBook() {
    const { book, position } = this.state;
    if (!this.page || !book || !this.look || this.shownBook === book) return;
    this.shownBook = book;
    this.restyle();
    const { part, word } = book.locate(position);
    this.tell({ type: "open", chapters: book.parts, at: { chapter: part, word } });
    this.paintMarks();
    if (this.state.skim) this.sendSkim();
    this.point();
  }

  /** A document processed again: highlights look for their words. */
  repair() {
    const { book } = this.state;
    if (book?.kind !== "text") return;
    const { words } = book.stream(0);
    const at = nowIso();
    let moved = false;
    const next = this.marks.all.map((a) => {
      if (a.deletedAt || !a.excerpt) return a;
      const hit = reanchor(words, { start: a.wordStart, end: a.wordEnd, excerpt: a.excerpt });
      if (!hit?.moved) return a;
      moved = true;
      return { ...a, wordStart: hit.start, wordEnd: a.kind === "bookmark" ? hit.start : hit.end, updatedAt: laterStamp(at, a.updatedAt) };
    });
    if (moved) this.marks.change(sortAnnotations(next));
  }

  // ---- the look ------------------------------------------------------------------------------

  setLook(look) {
    this.look = look;
    this.restyle();
    this.showBook();
  }

  /** Room the app keeps free above and below the text. */
  setInsets(top, bottom) {
    if (top === this.insets.top && bottom === this.insets.bottom) return;
    this.insets = { top, bottom };
    this.restyle();
  }

  restyle() {
    if (!this.look || !this.page) return;
    const own = readerSettings();
    const { palette, skin, still, screenReader } = this.look;
    // A screen reader reads on without stopping at every page.
    const settings = screenReader && own.layout === "auto" ? { ...own, layout: "scroll" } : own;
    const font = fontFor(settings, skin, this.state.book?.kind === "epub");
    const look = pageLook(settings, palette, { fontFamily: font.family, reduceMotion: still });
    const key = JSON.stringify([settings, look, this.insets]);
    if (key === this.styleKey) return;
    this.styleKey = key;
    this.tell({ type: "style", settings, look, insets: this.insets, ...(font.id === this.font ? {} : { fontCss: font.css() }) });
    this.font = font.id;
    this.tell({ type: "ruler", on: settings.ruler });
  }

  // ---- the page speaks -------------------------------------------------------------------------

  onPage(m) {
    const { book } = this.state;
    if (!book) return;
    switch (m.type) {
      case "need":
      case "retry":
        this.giveChapter(book, m.chapter);
        break;
      case "needMath": {
        const { MATH_KIT } = require("../reader-core/assets/math");
        this.tell({ type: "mathKit", ...MATH_KIT });
        break;
      }
      case "tokens":
        if (book.kind === "epub") book.learn(m.chapter, m);
        this.counted?.(m.chapter);
        break;
      case "quiet":
        if (book.kind === "epub") book.hush(m.chapter, m.ranges);
        break;
      case "page":
        this.turned(book, m);
        break;
      case "tap":
        this.tapped(book, m);
        break;
      case "corner":
        this.bookmark();
        break;
      case "leaveSkim":
        this.setSkim(false);
        break;
      case "select":
        this.selected(book, m);
        break;
      case "mark": {
        const a = this.state.marks.find((x) => x.id === m.id);
        if (a) this.set({ selection: { start: a.wordStart, end: a.wordEnd, text: a.excerpt, box: m.box, mark: a.id } });
        break;
      }
      case "jump":
        this.place = placeMoved(this.place, book.position(m.chapter, m.first), nowIso(), "turn");
        break;
      case "link":
        this.followLink(book, String(m.href), Boolean(m.external));
        break;
      case "key":
        this.key(m.key, Boolean(m.shift));
        break;
      case "pinch":
        this.pinch(m.scale, Boolean(m.done));
        break;
      case "haptic":
        hapticTick();
        break;
      case "bounds":
        if (m.dir > 0) this.finish();
        else announce("This is the first page.");
        break;
      default:
    }
  }

  giveChapter(book, index) {
    book.chapter(index).then(
      (chapter) => this.state.book === book && this.tell(chapter),
      (e) => {
        if (this.state.book !== book) return;
        this.tell({ type: "chapterError", index, message: e.offline ? "This chapter isn’t on this device yet. Connect to load it." : `This chapter couldn’t be loaded. ${e.message}` });
      }
    );
  }

  turned(book, m) {
    const first = book.position(m.chapter, m.first);
    const last = book.position(m.chapter, m.last);
    const { voice, voiceAt } = this.state;
    const byHand = m.reason === "turn" || m.reason === "scroll" || m.reason === "link";
    const reading = voice.on && voice.playing && voiceAt !== null;
    const away = reading && (voiceAt < first || voiceAt > last);
    const before = this.label(this.state.first);
    this.set({
      first,
      last,
      atStart: m.atStart && m.chapter === 0,
      atEnd: m.atEnd && m.chapter === book.parts - 1,
      ...(byHand ? { finished: false, selection: null } : {}),
    });

    if (byHand || m.reason === "go") {
      if (voice.on) this.setVoice({ away });
      if (!reading) {
        const target = this.place.position;
        // A place that was gone to stays what it is while it is on the screen;
        // reading on by eye is the first word there.
        if (byHand || target < first || target > last) {
          this.place = placeMoved(this.place, first, nowIso(), m.reason === "scroll" ? "scroll" : m.reason === "link" ? "jump" : "turn");
          this.moved(true);
        }
        if (byHand && this.label(first) !== before) announce(`Page ${this.label(first)}`);
      }
      this.active();
    } else if (m.reason === "voice" && voice.away) this.setVoice({ away: false });
    this.ribbon();
  }

  tapped(book, t) {
    const { voice, selection, skim } = this.state;
    if (selection) this.dropSelection();
    // One tap calls the controls, also while listening. Two on a word send the voice there.
    else if (voice.on && t.word >= 0 && (t.double || t.mouse)) this.listen(book.position(t.chapter, t.word));
    else if (!this.fixed) this.setSkim(!skim);
  }

  selected(book, s) {
    if (s.none || !s.done) {
      if (this.state.selection && !this.state.selection.mark) this.set({ selection: null });
      return;
    }
    this.set({ selection: { start: book.position(s.chapter, s.start), end: book.position(s.chapter, s.end), text: s.text, box: s.box, mark: null } });
  }

  followLink(book, href, external) {
    const inside = book.kind === "epub" ? book.resolve(href) : null;
    if (inside) {
      this.tell({ type: "go", chapter: inside.part, ...(inside.anchor ? { anchor: inside.anchor } : { word: 0 }) });
      if (this.state.voice.playing) return;
      this.place = placeMoved(this.place, packPosition(inside.part, 0), nowIso(), "jump");
      this.moved(true);
      return;
    }
    if (!external || !/^(https?:\/\/|mailto:|tel:)/i.test(href)) return;
    // A book is not to be trusted with where a tap leads: say it first.
    const where = /^https?:\/\/(?:[^/?#]*@)?([^/?#]+)/i.exec(href)?.[1] ?? href.slice(0, 80);
    const go = () => Linking.openURL(href).catch(() => Toast.show({ type: "error", text1: "Nothing on this device opens that link" }));
    Toast.show({ text1: `This link leads to ${where}`, action: { label: "Open", onPress: go } });
  }

  pinch(scale, done) {
    const { size } = readerSettings();
    const next = Math.min(40, Math.max(14, Math.round(size * scale)));
    this.set({ pinching: done ? null : next });
    if (done && next !== size) changeSettings({ size: next });
  }

  // ---- moving ------------------------------------------------------------------------------------

  turn(dir) {
    if (this.state.finished) {
      if (dir < 0) this.set({ finished: false });
    } else if (this.state.original !== null) this.showOriginal(this.state.original + dir);
    else this.tell({ type: "turn", dir });
  }

  /** Go to a position. Far away is a jump: the way back stays. */
  go(position, { flash = null, back = false } = {}) {
    const { book, first, last, voice } = this.state;
    if (!book) return;
    const { part, word } = book.locate(position);
    const from = book.position(part, 0);
    this.set({ finished: false, selection: null, original: null });
    this.tell({ type: "go", chapter: part, word, ...(flash ? { flash: [flash[0] - from, flash[1] - from] } : {}) });
    announce(`Page ${this.label(position)}`);
    // While the voice reads, the place is the voice's: this is only a look elsewhere.
    if (voice.playing) return;
    const near = (position >= first && position <= last) || apart(book, position, this.place.position) < 300;
    this.place = placeMoved(this.place, position, nowIso(), near || back ? "turn" : "jump");
    if (back) this.place = placeBackDone(this.place);
    this.moved(true);
  }

  /** false when the document has no such page. */
  goToPage(label) {
    const { book } = this.state;
    const to = book ? positionOfPage(book.timeline, book.pages, label) : null;
    if (to === null) return false;
    this.go(to);
    return true;
  }

  /** The first or the last page. */
  edge(which) {
    const { book } = this.state;
    if (!book) return;
    // Not by counting words: a cover has none.
    const last = book.parts - 1;
    this.go(which === "first" ? book.position(0, 0) : book.kind === "text" ? book.timeline.total - 1 : book.position(last, Math.max(0, book.timeline.lengths[last] - 1)));
  }

  goBack() {
    if (this.state.back !== null) this.go(this.state.back, { back: true });
  }
  dropBack() {
    this.place = placeBackDone(this.place);
    this.set({ back: null });
  }

  /** The place changed: show it, keep it here, tell the server soon. */
  moved(byHand) {
    const { position, back } = this.place;
    this.set({ position, back });
    const t = Date.now();
    if (byHand || t - this.keptAt > 3000) this.keepPlace();
    this.firstUnsent ||= t;
    // After a moment of quiet; a voice that never pauses: now and then, and
    // without a timer (there are none with the screen off).
    if (t - this.firstUnsent > 20000) this.sendPlace();
    else this.later("place", () => this.sendPlace(), 1500);
  }

  placeBody() {
    const { book, first, last } = this.state;
    const { position } = this.place;
    const t = book.timeline;
    const final = positionAt(t, t.total - 1);
    const done = position >= final || (last >= final && position >= first && position <= last);
    const { part, word } = book.locate(position);
    const label = this.label(position);
    return {
      progress: done ? 1 : Math.max(0, fractionOf(t, position)),
      lastWordIndex: book.kind === "epub" ? word : position,
      lastPage: book.kind === "epub" ? part : /^\d+$/.test(label) ? Number(label) : null,
    };
  }

  keepPlace() {
    const { position, at, unsent, heard } = this.place;
    const { book } = this.state;
    if (!at || !book) return;
    this.keptAt = Date.now();
    savePlace({ id: this.id, kind: book.kind, position, at, unsent, heard, chapter: book.hasChapters ? book.chapterTitle(position) : "", body: this.placeBody() });
  }

  /** What Home and the library say about it, without waiting for the server. */
  tellLibrary() {
    const { position, at, moved } = this.place;
    const { book } = this.state;
    if (!at || !book || !moved) return;
    appStore.dispatch(updateDocument({ id: this.id, readingProgress: this.placeBody().progress, lastReadAt: at, chapterTitle: book.hasChapters ? book.chapterTitle(position) : "" }));
  }

  kind() {
    return this.state.book?.kind ?? (this.state.doc?.type === "epub" ? "epub" : "text");
  }

  /** Where does the server think the person is? On opening and on every return. */
  async askPlace() {
    const { signal } = this.life;
    let session;
    try {
      session = await getProgress(this.id, signal);
      // (an EPUB's place is a chapter and a word: the kind has to be known)
      if (!this.state.doc && !this.state.book) this.set({ doc: { ...(await getDocument(this.id, signal)), id: this.id } });
    } catch (e) {
      if (signal.aborted || e.status === 404) return;
      // Not "never opened" but unknown: nothing is sent, and we ask again.
      this.later("askPlace", () => !this.answered && this.askPlace(), Math.min(60000, 2000 * 2 ** this.placeFails++));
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
  dropNearBack(book = this.state.book) {
    const { back, position } = this.place;
    if (book && back !== null && apart(book, back, position) <= 300) this.place = { ...this.place, back: null };
  }

  /** The place object may want the page somewhere else now (another device read on). */
  adopt() {
    const { book, voice } = this.state;
    this.set({ back: this.place.back });
    if (!this.place.go) {
      if (this.place.unsent) this.sendPlace();
      return;
    }
    if (!book) return; // it opens there
    this.place = placeShown(this.place);
    this.set({ position: this.place.position, finished: false });
    if (voice.on) this.stopVoice();
    const { part, word } = book.locate(this.place.position);
    this.tell({ type: "go", chapter: part, word, reason: "open" });
    this.keepPlace();
    if (this.place.back !== null) announce(`Moved to page ${this.label(this.place.position)}, where you stopped on another device.`);
  }

  async sendPlace() {
    this.drop("place");
    this.firstUnsent = 0;
    this.active(false);
    // askPlace goes on asking, and sends when it knows; without the text nobody
    // can say how far through it the place is (openBook sends then).
    if (!this.answered || !this.state.book) return;
    const sent = placeToSend(this.place);
    if (!sent) return;
    const body = { ...(sent.at ? { ...this.placeBody(), at: sent.at } : {}), ...(sent.seconds ? { timeSpentSec: Math.min(600, sent.seconds) } : {}) };
    try {
      const answer = await saveProgress(this.id, body);
      if (!this.same()) return;
      this.placeFails = 0;
      this.place = placeSent(this.place, sent, placeFromSession(answer, this.kind(), packPosition));
      this.keepPlace();
      if (!this.life.signal.aborted && this.place.go) this.adopt();
    } catch {
      // It is kept on this phone. When the server is there again it is asked
      // first: somebody may have read on elsewhere meanwhile. askPlace sends then.
      this.answered = false;
      if (!this.life.signal.aborted) this.later("askPlace", () => !this.answered && this.askPlace(), Math.min(120000, 5000 * 2 ** this.placeFails++));
    }
  }

  /** Something was read: count the seconds since the last sign of it. */
  active(sign = true) {
    const t = Date.now();
    const reading = (inFront() && this.seen) || this.state.voice.playing;
    if (reading && this.state.book) this.place = placeRead(this.place, Math.min(IDLE_READER_S, (t - this.lastActive) / 1000));
    if (sign || reading) this.lastActive = t;
  }

  /** To the background, or closing. */
  leaving() {
    this.draft?.();
    if (!this.state.book) return;
    this.keepPlace();
    this.sendPlace();
    this.marks.flush();
    this.tellLibrary();
  }

  /** In front again, or the server is. */
  returned() {
    this.lastActive = Date.now();
    this.point(); // the page heard nothing meanwhile
    this.askPlace();
    this.marks.sync();
    if (this.state.phase === "problem" && this.state.problem?.kind === "offline") this.retry();
    else if (this.state.offline) this.check();
  }

  // ---- controls around the page ---------------------------------------------------------------------

  /** The bars stay and the page isn't shrunk. */
  setFixed(fixed) {
    this.fixed = fixed;
    if (fixed && this.state.skim) this.setSkim(false);
  }
  setSkim(on) {
    this.set({ skim: on, selection: null, ...(on ? {} : { panel: null }) });
    this.sendSkim();
  }
  setSkimBars(top, bottom) {
    this.skimBars = { top, bottom };
    if (this.state.skim) this.sendSkim();
  }
  sendSkim() {
    this.tell({ type: "skim", on: this.state.skim, ...this.skimBars });
  }
  toggleBars() {
    if (!this.fixed) this.setSkim(!this.state.skim);
  }

  open(panel) {
    if (panel !== "note") this.tell({ type: "clear" });
    this.set({ panel, ...(panel === "note" ? {} : { selection: null }) });
    if (panel === "recap") this.catchUp();
  }
  close() {
    // A finished note doesn’t leave the bar of its highlight over the page.
    this.set({ panel: null, quote: "", ...(this.state.panel === "note" ? { selection: null } : {}) });
  }
  toggle(panel) {
    if (this.state.panel === panel) this.close();
    else this.open(panel);
  }

  /** What Android's Back (or Escape) closes. false: nothing was open. */
  backOut() {
    const s = this.state;
    if (s.selection && !s.panel) this.dropSelection();
    else if (s.panel) this.close();
    else if (s.finished) this.set({ finished: false });
    else if (s.original !== null) this.hideOriginal();
    else if (s.skim) this.setSkim(false);
    else return false;
    return true;
  }

  finish() {
    const { book } = this.state;
    if (!book) return;
    this.set({ finished: true, skim: false, selection: null });
    this.sendSkim();
    this.place = placeMoved(this.place, positionAt(book.timeline, book.timeline.total - 1), nowIso(), "turn");
    this.moved(true);
    announce(`You finished “${book.title}”.`);
  }
  readAgain() {
    this.set({ finished: false });
    this.edge("first");
    this.dropBack(); // nobody means to go back to the end
  }

  // ---- bookmarks, highlights, notes ---------------------------------------------------------------------

  label(position) {
    const { book } = this.state;
    return book ? pageLabelAt(book.timeline, book.pages, position) : null;
  }

  paintMarks() {
    const { book, marks } = this.state;
    if (!book) return;
    const items = [];
    for (const a of marks) {
      if (a.kind !== "highlight") continue;
      const from = book.locate(a.wordStart);
      const to = book.locate(a.wordEnd);
      // One from an older app can run over the end of a part.
      for (let c = from.part; c <= to.part; c++) {
        items.push({ id: a.id, chapter: c, start: c === from.part ? from.word : 0, end: c === to.part ? to.word : 1e9, color: a.color, note: Boolean(a.note) && c === to.part });
      }
    }
    this.tell({ type: "marks", items });
    this.ribbon();
  }
  ribbon() {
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
    const r = toggleBookmark(before, { id: uuid(), start: first, end: last, excerpt: book.excerpt(first, Math.min(last, first + 11)), page: this.label(first) }, nowIso());
    this.marks.change(r.items);
    if (r.added) announce("Bookmark added.");
    else this.withUndo("Bookmark removed", before, r.items);
  }

  /** Deleting shows Undo: it puts the same items back, newer than their deletion. */
  withUndo(text, before, after) {
    const lost = new Map(before.filter((a) => !a.deletedAt).map((a) => [a.id, a]));
    const gone = new Set(after.filter((a) => a.deletedAt && lost.has(a.id)).map((a) => a.id));
    const restore = () => {
      const at = nowIso();
      this.marks.change(sortAnnotations(this.marks.all.map((a) => (gone.has(a.id) && a.deletedAt ? { ...lost.get(a.id), updatedAt: laterStamp(at, a.updatedAt), deletedAt: null } : a))));
      announce("Restored.");
    };
    Toast.show({ text1: text, action: { label: "Undo", onPress: restore }, visibilityTime: 6000 });
  }

  /** Colour the selection, or give the open highlight another colour. */
  highlight(color) {
    const s = this.state.selection;
    if (!s) return;
    if (s.mark) this.marks.change(editAnnotation(this.marks.all, s.mark, { color }, nowIso()));
    else this.addMark(s, color);
    this.dropSelection();
  }
  addMark(s, color) {
    const excerpt = (a, b) => this.state.book?.excerpt(a, b) || s.text;
    const r = addHighlight(this.marks.all, { id: uuid(), wordStart: s.start, wordEnd: s.end, color, page: this.label(s.start) }, nowIso(), excerpt);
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
  openNote(id) {
    const a = this.state.marks.find((x) => x.id === id);
    if (a) this.set({ selection: { start: a.wordStart, end: a.wordEnd, text: a.excerpt, box: null, mark: id }, panel: "note" });
  }
  /** A note is being typed: `save` writes it down before the app goes to the background. Answers the end of it, which saves too. */
  typing(save) {
    this.draft = save;
    return () => {
      save();
      if (this.draft === save) this.draft = null;
    };
  }
  saveNote(id, note) {
    const a = this.marks.all.find((x) => x.id === id);
    if (a && !a.deletedAt && a.note !== note.trim()) this.marks.change(editAnnotation(this.marks.all, id, { note }, nowIso()));
  }

  remove(id) {
    const before = this.marks.all;
    const a = before.find((x) => x.id === id);
    if (!a) return;
    const after = deleteAnnotation(before, id, nowIso());
    this.marks.change(after);
    this.set({ selection: null });
    if (this.state.panel === "note") this.close();
    this.withUndo(a.kind === "bookmark" ? "Bookmark removed" : a.note ? "Highlight and note removed" : "Highlight removed", before, after);
  }

  dropSelection() {
    this.tell({ type: "clear" });
    this.set({ selection: null });
  }
  async copySelection() {
    const s = this.state.selection;
    if (!s) return;
    const done = await copyText(s.text);
    Toast.show(done ? { text1: "Copied" } : { type: "error", text1: "Copying doesn’t work here" });
    this.dropSelection();
  }

  notesMarkdown() {
    const { book, marks } = this.state;
    return book ? annotationsMarkdown({ title: book.title, author: book.author }, marks, (a) => book.chapterTitle(a.wordStart)) : "";
  }

  // ---- search, questions, sources ------------------------------------------------------------------------------

  async find(query) {
    const { book } = this.state;
    this.searching?.abort();
    const mine = new AbortController();
    this.searching = mine;
    const q = query.trim();
    if (!book || !q) {
      this.set({ search: { ...NO_SEARCH, query } });
      return;
    }
    this.set({ search: { ...this.state.search, query, busy: true, error: null, at: -1 } });
    try {
      const r = await book.search(q, mine.signal);
      if (mine.signal.aborted) return;
      this.set({ search: { query, busy: false, hits: r.hits, more: r.more, error: null, at: -1 } });
      announce(r.hits.length === 0 ? "Nothing found." : `${r.hits.length}${r.more ? " or more" : ""} ${r.hits.length === 1 ? "place" : "places"}.`);
    } catch (e) {
      if (mine.signal.aborted) return;
      this.set({ search: { ...NO_SEARCH, query, error: e.offline ? "Searching a book needs a connection." : e.message } });
    }
  }
  openHit(i) {
    const hit = this.state.search.hits?.[i];
    if (!hit) return;
    this.set({ search: { ...this.state.search, at: i } });
    this.go(hit.start, { flash: [hit.start, hit.end] });
  }

  /** Ask about the selected words: the panel opens with them. */
  askAbout(text) {
    this.open("ask");
    this.set({ quote: text });
  }
  /** `explain`: only the passage, in plain words. The answer is this document's, whatever is open when it comes. */
  async ask(question, { explain = false } = {}) {
    const { quote, asking } = this.state;
    if (asking) return;
    this.set({ asking: question, askError: null });
    try {
      const r = await askReaderQuestion({ documentId: this.id, question: quote && !explain ? `About this passage: “${quote}”\n\n${question}` : question, excerpt: quote, kind: explain ? "explain" : "" });
      if (!this.same()) return;
      appStore.dispatch(addAnswer({ id: uuid(), documentId: this.id, question, answer: r.answer, sources: r.citations || [], at: nowIso(), ...(r.crisis ? { crisis: true } : {}) }));
      this.set({ asking: null, quote: "" });
      announce("The answer is here.");
    } catch (e) {
      this.set({ asking: null, askError: { question, explain, text: e.message } });
    }
  }

  /** One of an answer's sources: go to the passage and flash it; at least to its page. */
  async cite({ excerpt, page }) {
    const { book } = this.state;
    if (!book) return false;
    const hit = excerpt ? await book.find(excerpt).catch(() => null) : null;
    if (hit) this.go(hit.start, { flash: [hit.start, hit.end] });
    else if (book.kind === "epub" || typeof page !== "number" || !this.goToPage(String(page))) {
      Toast.show({ text1: "That passage wasn’t found on the page" });
      return false;
    }
    return true;
  }

  // ---- catch me up ------------------------------------------------------------------------------------------------

  /** Is there enough before the place to remind anyone of? */
  recapFits() {
    const { book } = this.state;
    return Boolean(book) && offsetOf(book.timeline, this.place.position) >= RECAP_WORDS;
  }

  async catchUp() {
    const { book } = this.state;
    if (!book) return;
    this.set({ offerRecap: false, recap: { busy: true, recap: null, local: null, note: null } });
    const { part, word } = book.locate(this.place.position);
    const { signal } = this.life;
    try {
      const recap = await getRecap(this.id, book.kind === "epub" ? { chapter: part, word } : { chapter: 0, word: this.place.position }, signal);
      this.set({ recap: { busy: false, recap, local: null, note: null } });
      announce("The recap is ready.");
    } catch (e) {
      if (signal.aborted) return;
      const note =
        e.status === 422
          ? "There is too little before this page for a recap."
          : e.offline
            ? "A recap needs a connection. Here is the last thing before this page."
            : `The recap didn’t work this time. ${e.message}`;
      this.set({ recap: { busy: false, recap: null, local: this.lastWords(), note } });
    }
  }
  dismissRecap() {
    this.set({ offerRecap: false });
  }

  /** The three sentences before the place, and the highlights made last. */
  lastWords() {
    const { book, marks } = this.state;
    const s = book?.stream(this.place.position);
    if (!s) return null;
    const at = Math.max(0, this.place.position - s.start);
    let from = at;
    for (let i = 0; i < 3; i++) from = sentenceBefore(s.sentenceEnd, Math.max(0, from - 1));
    const latest = marks.filter((a) => a.kind === "highlight" && a.wordStart < this.place.position).sort((a, b) => (a.updatedAt < b.updatedAt ? 1 : -1));
    return { text: at > 0 ? s.words.slice(from, at).join(" ") : "", marks: latest.slice(0, 3) };
  }

  // ---- original pages ----------------------------------------------------------------------------------------------------

  /** The number of page pictures, 0 when the document has none. */
  get originals() {
    const { doc } = this.state;
    return doc && PAGE_KINDS.includes(doc.type) ? (doc.pageCount ?? 0) : 0;
  }
  /** The original page the place is on. */
  pageHere() {
    const n = parseInt(this.label(this.place.position) ?? "", 10);
    return Number.isFinite(n) && this.state.book?.pages.real ? n : 1;
  }
  /** Looking at the pages never moves the reading place. */
  showOriginal(n = this.pageHere()) {
    if (!this.originals) return;
    const to = Math.min(this.originals, Math.max(1, n));
    if (to === this.state.original) return;
    if (this.state.original === null) {
      this.pause();
      this.set({ skim: false, selection: null });
      this.sendSkim();
    } else announce(`Page ${to}`);
    this.set({ original: to, panel: null });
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
  async originalUrl(n, fresh = false) {
    return pageImageUrl(this.id, n, await ticketFor(this.id, fresh));
  }

  // ---- the voice -------------------------------------------------------------------------------------------------------------

  voiceSettings() {
    this.drop("voice");
    const { wpm, voice, voices } = appStore.getState().ui;
    const lang = this.state.book?.lang ?? "en";
    this.engine.setSettings({ voice: voices[lang] ?? null, wpm, pitch: PITCH[voice] ?? 1, lang });
  }

  /** Read aloud: from here, from the selection, from where the voice was if that is on this page, else from the first word on it. */
  listen(from) {
    const { book, voiceAt, first, last, selection, original, finished } = this.state;
    if (!book) return;
    let at = from ?? selection?.start ?? (voiceAt !== null && voiceAt >= first && voiceAt <= last ? voiceAt : null);
    if (original !== null) {
      const to = positionOfPage(book.timeline, book.pages, String(original));
      if (to !== null && original !== this.pageHere()) at = to;
      Toast.show({ text1: `Reading aloud works in flowing text. Switched over at page ${original}.` });
      this.set({ original: null });
      if (at !== null) this.go(at);
    }
    if (at === null) {
      // The place itself when it is on this page: a chapter can start half way down.
      // Not the last word of all: that would be over before it began.
      const { position } = this.place;
      const end = positionAt(book.timeline, book.timeline.total - 1);
      at = position >= first && position <= last && position < end ? position : first;
    }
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
  /** On from where it was, wherever the page is (the notification, a headset). */
  resume() {
    const { voice, voiceAt } = this.state;
    if (voice.on && !voice.playing && voiceAt !== null) this.playFrom(voiceAt);
  }
  pause() {
    this.carry += 1;
    this.interrupted = false;
    this.setVoice({ loading: false });
    this.engine.pause();
  }

  /** Close the voice: its bar, its notification and its mark on the page go. */
  stopVoice() {
    this.carry += 1;
    this.interrupted = false;
    this.engine.stop();
    this.set({ voiceAt: null, ...(["speed", "sleep", "voice"].includes(this.state.panel) ? { panel: null } : {}) });
    this.setVoice(CLOSED_VOICE);
    this.tell({ type: "hush" });
    this.keepPlace();
    // It read on behind another page of the app: now nobody needs the document.
    if (!this.seen) this.stop();
  }

  async playFrom(position) {
    const { book } = this.state;
    if (!book) return;
    const turn = ++this.carry;
    this.interrupted = false;
    this.voiceSettings();
    const { sleep } = this.state.voice;
    this.setVoice({ on: true, away: false, message: null, ...(sleep?.kind === "time" && sleep.until < Date.now() ? { sleep: null } : {}) });
    let s = book.stream(position);
    if (!s) {
      this.engine.pause();
      this.set({ voiceAt: position });
      this.setVoice({ loading: true });
      try {
        // The page knows a chapter best; when it isn't loading this one, plain code counts it.
        const { part } = book.locate(position);
        if (this.page && inFront() && part === book.locate(this.state.first).part) await Promise.race([this.untilCounted(part), wait(1500)]);
        s = await book.loadStream(position);
      } catch (e) {
        if (turn === this.carry) this.setVoice({ loading: false, message: e.offline ? "This chapter isn’t on this device yet. Connect to hear it." : e.message });
        return;
      }
      if (turn !== this.carry) return;
    }
    this.setVoice({ loading: false });
    this.stream = s;
    // Nothing to say in this chapter (a cover, a blank page): the next one.
    const at = position - s.start;
    if (!s.speech.slice(at).some(Boolean)) {
      this.set({ voiceAt: position });
      this.goOn(position);
      return;
    }
    this.engine.setStream(s);
    this.engine.setLimit(this.chapterLimit(position));
    this.engine.play(at);
  }

  untilCounted(part) {
    return new Promise((resolve) => {
      this.counted = (chapter) => {
        if (chapter !== part) return;
        this.counted = null;
        resolve();
      };
    });
  }

  /** The next chapter's words, before they are needed. */
  lookAhead(book, position) {
    if (book.kind !== "epub") return;
    const { part, word } = book.locate(position);
    if (part + 1 >= book.parts || this.ahead === part + 1) return;
    if (word < LOOK_AHEAD && book.timeline.lengths[part] > LOOK_AHEAD * 2) return;
    this.ahead = part + 1;
    book.loadStream(packPosition(part + 1, 0)).catch(() => {
      this.ahead = -1; // no connection just now
    });
  }

  /** The end of a book's chapter: into the next one that has words. */
  async goOn(position) {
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
      const at = packPosition(next, 0);
      let s = book.stream(at);
      if (!s) {
        try {
          s = await book.loadStream(at);
        } catch (e) {
          if (turn !== this.carry) return;
          this.engine.pause();
          this.set({ voiceAt: at });
          this.setVoice({ loading: false, message: e.offline ? "The next chapter isn’t on this device yet. Connect to go on." : e.message });
          return;
        }
        if (turn !== this.carry) return;
      }
      if (s.speech.some(Boolean)) {
        this.setVoice({ loading: false });
        this.stream = s;
        this.engine.goOnWith(s);
        return;
      }
    }
    this.finish();
    this.stopVoice();
  }

  spoke(i) {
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
    this.lookAhead(book, position);
    this.showOnPhone();
    // Time to sleep: to the end of this sentence, then quiet.
    if (voice.sleep?.kind === "time" && Date.now() >= voice.sleep.until && voice.playing) this.engine.setLimit(sentenceAt(s.sentenceEnd, i)[1] + 1);
  }

  /** Show on the page where the voice is. With the screen off nobody looks, and what is sent would pile up. */
  point() {
    const { book, voice, voiceAt, first, last } = this.state;
    const s = this.stream;
    if (!book || !s || voiceAt === null || !voice.on || !inFront()) return;
    const { part, word } = book.locate(voiceAt);
    const from = book.position(part, 0) - s.start;
    const [a, b] = sentenceAt(s.sentenceEnd, Math.max(0, voiceAt - s.start));
    const follow = readerSettings().follow && !voice.away;
    this.tell({ type: "speak", chapter: part, word, sentence: [a - from, b - from], playing: voice.playing, follow });
    if (!follow && voice.playing && !voice.away && (voiceAt < first || voiceAt > last)) this.setVoice({ away: true });
  }

  /** The words the voice gets are made anew. */
  equationsChanged(how) {
    const { book, voice, voiceAt } = this.state;
    if (!book) return;
    book.sayEquations(how);
    if (voice.playing && voiceAt !== null) this.playFrom(voiceAt);
  }

  voiceState(s, why) {
    const was = this.state.voice.playing;
    const playing = s === "playing";
    if (s === "idle" && !this.state.voice.on) return;
    this.setVoice({ playing, message: s === "error" ? why : null });
    if (s === "error") announce(why, { assertive: true });
    if (was === playing) return;
    appStore.dispatch(setReader({ playing }));
    this.keysNow();
    this.screenNow();
    this.point();
    if (was) {
      this.active(false);
      this.keepPlace();
      this.sendPlace();
      this.tellLibrary();
    }
  }

  voiceEnded(why) {
    const { voiceAt, book } = this.state;
    if (voiceAt === null || !book) return;
    if (why === "end") this.goOn(voiceAt);
    else this.asleep(Math.min(voiceAt + 1, positionAt(book.timeline, book.timeline.total - 1)));
  }

  /** The notification: its title and chapter, and whether it plays. */
  showOnPhone() {
    const { voice, voiceAt, book } = this.state;
    const now = voice.on && book ? { title: book.title, chapter: (book.hasChapters && voiceAt !== null && book.chapterTitle(voiceAt)) || book.author || "", playing: voice.playing || voice.loading } : null;
    const key = JSON.stringify(now);
    if (key === this.told) return;
    this.told = key;
    showVoice(now);
  }
  command(c) {
    if (c === "play") this.resume();
    else if (c === "pause") this.pause();
    else if (c === "next") this.sentence(1);
    else if (c === "previous") this.sentence(-1);
    else if (c === "stop") this.stopVoice();
    else if (c === "interrupted" && this.state.voice.playing) {
      this.pause();
      this.interrupted = true;
    } else if (c === "over" && this.interrupted) this.resume();
  }

  backToVoice() {
    const { voiceAt, book } = this.state;
    if (voiceAt === null || !book) return;
    this.setVoice({ away: false });
    const { part, word } = book.locate(voiceAt);
    this.tell({ type: "go", chapter: part, word, reason: "voice" });
    this.point();
  }

  sentence(dir) {
    this.step(dir, sentenceBefore, sentenceAfter, (s) => s.sentenceEnd);
  }
  paragraph(dir) {
    this.step(dir, paragraphBefore, paragraphAfter, (s) => s.paraOf);
  }
  step(dir, before, after, listOf) {
    const { voice, voiceAt, book } = this.state;
    const s = this.stream;
    if (!voice.on || !s || voiceAt === null || !book) return;
    const i = voiceAt - s.start;
    const to = (dir < 0 ? before : after)(listOf(s), i);
    // At either end of a chapter: over into the next one.
    if (to === i || (dir < 0 && i === 0)) {
      const part = book.locate(voiceAt).part + dir;
      if (book.kind === "epub" && part >= 0 && part < book.parts) this.seek(packPosition(part, 0));
      return;
    }
    this.seek(s.start + to);
  }
  /** Move the voice: it goes on from there, or waits there if it is paused. */
  seek(position) {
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

  /** kind: "time" (with minutes), "chapter", or null. It ends in spoke(): with the screen off there are no timers. */
  setSleep(kind, minutes = 0) {
    this.setVoice({ sleep: kind ? { kind, minutes, until: Date.now() + minutes * 60000 } : null });
    const { voiceAt } = this.state;
    this.engine.setLimit(voiceAt === null ? null : this.chapterLimit(voiceAt));
    announce(!kind ? "Sleep timer off." : kind === "chapter" ? "Reading stops at the end of this chapter." : `Reading stops in ${minutes} minutes.`);
  }
  /** Where "end of chapter" is in the words being read, when that is what the timer says. */
  chapterLimit(position) {
    const { book, voice } = this.state;
    if (voice.sleep?.kind !== "chapter" || book?.kind !== "text") return null;
    return book.timeline.starts[chapterOf(book.timeline, position) + 1] ?? null;
  }
  asleep(next) {
    this.engine.pause();
    this.set({ voiceAt: next });
    this.setVoice({ sleep: null, loading: false });
    this.place = placeMoved(this.place, next, nowIso(), "voice");
    this.moved(true);
    Toast.show({ text1: "The sleep timer stopped the voice" });
  }

  // ---- keys --------------------------------------------------------------------------------------------------------------------------

  /** A key of a hardware keyboard, or a volume key. true when it was used. */
  key(key, shift = false) {
    const s = this.state;
    if (key === "Escape") return this.backOut();
    if (!s.book && s.original === null) return false;
    const rtl = s.book?.rtl ? -1 : 1;
    const settings = readerSettings();
    const does = {
      ArrowRight: () => (shift ? this.sentence(rtl) : this.turn(rtl)),
      ArrowLeft: () => (shift ? this.sentence(-rtl) : this.turn(-rtl)),
      PageDown: () => this.turn(1),
      PageUp: () => this.turn(-1),
      Home: () => (s.original !== null ? this.showOriginal(1) : this.edge("first")),
      End: () => (s.original !== null ? this.showOriginal(this.originals) : this.edge("last")),
      ArrowDown: shift ? () => this.paragraph(1) : settings.ruler ? () => this.tell({ type: "line", by: 1 }) : null,
      ArrowUp: shift ? () => this.paragraph(-1) : settings.ruler ? () => this.tell({ type: "line", by: -1 }) : null,
      Enter: s.skim ? null : () => this.toggleBars(),
      " ": () => this.toggleListen(),
      b: () => s.original === null && this.bookmark(),
      "/": () => this.open("search"),
      t: () => this.toggle("contents"),
      d: () => this.toggle("display"),
      s: () => this.toggle("study"),
      f: () => this.toggleBars(),
      r: () => {
        changeSettings({ ruler: !settings.ruler });
        announce(settings.ruler ? "Reading ruler off." : "Reading ruler on.");
      },
    }[key.length === 1 ? key.toLowerCase() : key];
    if (!does || (shift && key.length === 1)) return false;
    does();
    return true;
  }
}

// ---- one document at a time ------------------------------------------------------------

let open = null;
/** The session of the document in the reader, or null. */
export const openNow = () => open;

/** Open a document, or go on with it when it is the open one. wish: { listen, ask } */
export function openDocument(id, wish) {
  if (open?.id === id) {
    open.again(wish);
    return open;
  }
  open?.stop();
  open = new ReaderSession(id);
  return open.start(wish);
}
