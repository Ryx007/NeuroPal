import AsyncStorage from "@react-native-async-storage/async-storage";
import { Platform } from "react-native";

// Reading aloud on the phone's own voices (expo-speech), with the word being
// spoken.
//
// The reader hands over a stream of words (what each one sounds like, where
// sentences and paragraphs end); this speaks it from any word and says where it
// is. What it has to cope with:
//
//   · "175 words a minute" is a promise, `rate` is not: every voice has its own
//     pace at rate 1. What is spoken is timed, sentence by sentence with the
//     pauses between, and the rate corrected (EXA-10).
//   · Not every voice says which word it is at. Until one does, an estimate moves
//     the word, and the start of each sentence puts it right again.
//   · With the screen off, Android runs no timers here, only the voice's own
//     events arrive. So nothing that keeps the voice going waits for a timer:
//     one sentence is always queued behind the one being spoken, and the end of
//     one brings the next.
//   · Somebody else can stop the phone's voice (the voice list in Settings
//     says a line): then this one is paused, and says so (EXA-35).

const Speech = () => require("expo-speech");
const web = Platform.OS === "web";

/** Words a minute at rate 1, until a voice has been timed. */
export const TYPICAL_WPM = 175;
const MIN_RATE = 0.3;
const MAX_RATE = 3;
/** Seconds of speech in one piece, at most. Chrome falls silent after about 15. */
const LONGEST = web ? 10 : 30;

// ---- how fast each voice really is ---------------------------------------------

const PACE_KEY = "np.voicepace.v1";
let paces = {}; // voice → [words spoken, minutes they would have taken at rate 1]
let pacesChanged = false;
AsyncStorage.getItem(PACE_KEY)
  .then((text) => {
    for (const [voice, p] of Object.entries(JSON.parse(text || "{}"))) if (p?.[0] > 0 && p[1] > 0) paces[voice] ??= p;
  })
  .catch(() => {});

function keepPaces() {
  if (!pacesChanged) return;
  pacesChanged = false;
  AsyncStorage.setItem(PACE_KEY, JSON.stringify(Object.fromEntries(Object.entries(paces).slice(-40)))).catch(() => {});
}

/** Words a minute this voice speaks at rate 1. The first sentences lean on the typical value. */
export function paceOf(voice) {
  const [words, minutes] = paces[voice] ?? [0, 0];
  const lean = 30;
  return Math.min(400, Math.max(60, (words + lean) / (minutes + lean / TYPICAL_WPM)));
}

function learnPace(voice, words, ms, rate) {
  const wpm = (words * 60000) / ms / rate;
  if (words < 5 || ms < 600 || wpm < 40 || wpm > 600) return; // a stall, a cut or a clock that jumped
  let [w, m] = paces[voice] ?? [0, 0];
  if (w > 400) [w, m] = [w / 2, m / 2]; // recent speech counts more
  paces = { ...paces, [voice]: [w + words, m + words / wpm] };
  pacesChanged = true;
}

/** The rate that makes a voice speak this many words a minute. */
export const rateFor = (wpm, voice) => Math.round(Math.min(MAX_RATE, Math.max(MIN_RATE, wpm / paceOf(voice))) * 100) / 100;

// ---- the voice -------------------------------------------------------------------

function weightOf(word) {
  let w = word.length + 1;
  if (/[,;:)\]–—]$/.test(word)) w += 3;
  else if (/[.!?…]["”’)]*$/.test(word)) w += 6;
  return w;
}

export class ReadAloud {
  /**
   * onWord(i)            the word being spoken
   * onState(state, why)  "idle" | "playing" | "paused" | "error"
   * onEnd("end"|"limit") the last word was spoken, or the one before the limit; it
   *                      counts as playing until the owner goes on, pauses or stops
   */
  constructor({ onWord, onState, onEnd }) {
    this.tell = { onWord, onState, onEnd };
    this.stream = null;
    this.total = 0;
    this.settings = { voice: null, wpm: TYPICAL_WPM, pitch: 1, lang: "en" };
    this.state = "idle";
    this.turn = 0; // every start and stop counts up: what an older one still says is ignored
    this.word = 0;
    this.limit = null;
    this.sent = []; // pieces the phone has: the first is being spoken
    this.rate = 0;
    this.last = null; // the piece before, for timing the voice
    this.exact = new Set(); // voices that say which word they are at
    this.timers = new Set();
    this.estimator = null;
  }

  /** Stop before this word, at the end of a sentence (the sleep timer). null = read on. */
  setLimit(i) {
    // What the phone already has will be said.
    const end = this.sent.length > 1 ? this.sent[1].end : 0;
    this.limit = i === null ? null : Math.max(i, end);
  }

  /** Other words; play() starts them. */
  setStream(stream) {
    if (stream === this.stream) return;
    this.halt();
    this.stream = stream;
    this.total = stream ? stream.speech.length : 0;
    this.word = 0;
  }

  /** Straight on into the next chapter. */
  goOnWith(stream) {
    this.halt();
    this.stream = stream;
    this.total = stream.speech.length;
    this.limit = null;
    this.start(0);
  }

  /** { voice, wpm, pitch, lang }. While speaking, it goes on from the word it is at. */
  setSettings(next) {
    const same = Object.keys(next).every((k) => next[k] === this.settings[k]);
    if (same) return;
    this.settings = { ...this.settings, ...next };
    this.rate = 0;
    if (this.state === "playing") this.play(this.word);
  }

  play(from = this.word) {
    if (!this.stream || !this.total) return;
    this.halt();
    this.start(Math.max(0, Math.min(this.total - 1, Math.floor(from) || 0)));
  }

  pause() {
    if (this.state !== "playing") return;
    this.halt();
    this.set("paused");
  }

  stop() {
    this.halt();
    if (this.state !== "idle") this.set("idle");
  }

  // ---- inside --------------------------------------------------------------------

  set(state, why) {
    this.state = state;
    if (state !== "playing") keepPaces();
    this.tell.onState(state, why);
  }

  halt() {
    this.turn += 1;
    for (const t of this.timers) clearTimeout(t);
    this.timers.clear();
    this.stopEstimate();
    this.last = null;
    const talking = this.sent.length > 0;
    this.sent = [];
    if (talking) Promise.resolve(Speech().stop()).catch(() => {});
  }

  later(fn, ms) {
    const { turn } = this;
    const t = setTimeout(() => {
      this.timers.delete(t);
      if (turn === this.turn) fn();
    }, ms);
    this.timers.add(t);
  }

  start(from) {
    this.word = from;
    this.next = from;
    this.tell.onWord(from);
    if (this.state !== "playing") this.set("playing");
    // (Chrome can swallow what follows a stop at once.)
    if (web) this.later(() => this.feed(), 60);
    else this.feed();
  }

  /** Give the phone the sentence being due and the one after it. */
  feed() {
    const { turn } = this;
    while (this.sent.length < 2 && this.next < this.total && !(this.limit !== null && this.next >= this.limit)) {
      const piece = this.pieceFrom(this.next);
      this.next = piece.end;
      // A figure, or an equation that isn't read: nothing to say.
      if (!piece.text) continue;
      this.sent.push(piece);
      this.say(piece);
      if (turn !== this.turn) return;
    }
    if (this.sent.length) return;
    this.halt();
    this.tell.onEnd(this.next < this.total ? "limit" : "end");
  }

  pieceFrom(first) {
    const { speech, sentenceEnd, paraOf } = this.stream;
    const most = Math.max(8, Math.round((this.settings.wpm * LONGEST) / 60));
    let end = first;
    let spoken = 0;
    let clause = -1;
    while (end < this.total) {
      const i = end;
      end += 1;
      const word = speech[i];
      if (word) {
        spoken += 1;
        if (/[,;:)–—]$/.test(word) && spoken >= most / 2) clause = end;
      }
      if (sentenceEnd[i] || (end < this.total && paraOf[end] !== paraOf[i])) break;
      if (spoken >= most) {
        if (clause > first) end = clause;
        break;
      }
    }
    const piece = { first, end, text: "", offsets: [], words: [], weights: [], started: 0, exact: false };
    let weight = 0;
    for (let i = first; i < end; i++) {
      const word = speech[i];
      if (!word) continue;
      if (piece.text) piece.text += " ";
      piece.offsets.push(piece.text.length);
      piece.words.push(i);
      piece.text += word;
      weight += weightOf(word);
      piece.weights.push(weight);
    }
    return piece;
  }

  voiceKey() {
    return this.settings.voice || `default ${this.settings.lang}`;
  }

  say(piece) {
    const { turn } = this;
    const { voice, wpm, pitch, lang } = this.settings;
    // Small corrections are left out: nobody should hear them.
    const want = rateFor(wpm, this.voiceKey());
    if (!this.rate || Math.abs(want / this.rate - 1) > 0.05) this.rate = want;
    piece.rate = this.rate;
    const live = (fn) => (e) => {
      if (turn === this.turn) fn(e);
    };
    Promise.resolve()
      .then(() =>
        Speech().speak(piece.text, {
          rate: piece.rate,
          pitch,
          language: lang,
          ...(voice ? { voice } : {}),
          onStart: live(() => this.started(piece)),
          onBoundary: live((e) => this.boundary(piece, e)),
          onDone: live(() => this.done(piece)),
          // Not by us (halt() counts `turn` up first): the voice list said a line.
          onStopped: live(() => this.pause()),
          onError: live((e) => this.failed(e)),
        })
      )
      .catch(live((e) => this.failed(e)));
    if (this.sent[0] === piece) {
      this.later(() => {
        if (!piece.started) this.fail("Read aloud didn’t start. Check that this device has a voice installed, or choose another one.");
      }, 10000);
    }
  }

  started(piece) {
    const now = Date.now();
    piece.started = now;
    // From the start of one sentence to the start of the next: the pause is part of the pace.
    if (this.last) learnPace(this.voiceKey(), this.last.words, now - this.last.at, this.last.rate);
    this.last = { words: piece.words.length, at: now, rate: piece.rate };
    this.stopEstimate();
    this.at(piece.words[0]);
    if (!this.exact.has(this.voiceKey())) this.estimate(piece);
    else {
      this.later(() => {
        if (this.sent[0] === piece && !piece.exact) this.estimate(piece);
      }, 1200);
    }
    // No end ever came (some browsers): on with the next instead of hanging.
    const expected = piece.weights.at(-1) * this.unit(piece);
    this.later(() => {
      if (this.sent[0] !== piece) return;
      this.halt();
      this.next = piece.end;
      this.feed();
    }, expected * 3 + 8000);
  }

  boundary(piece, e) {
    if (this.sent[0] !== piece || typeof e?.charIndex !== "number" || (e.name && e.name !== "word")) return;
    piece.exact = true;
    this.exact.add(this.voiceKey());
    this.stopEstimate();
    let lo = 0;
    let hi = piece.offsets.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (piece.offsets[mid] <= e.charIndex) lo = mid;
      else hi = mid - 1;
    }
    this.at(piece.words[lo]);
  }

  done(piece) {
    if (this.sent[0] !== piece) return;
    this.stopEstimate();
    this.sent.shift();
    this.word = Math.min(this.total - 1, piece.end);
    this.feed();
  }

  failed(e) {
    if (/interrupted|canceled/i.test(String(e?.message || e))) return;
    this.fail("This voice stopped by itself. Press Play to go on, or choose another voice.");
  }

  fail(why) {
    this.halt();
    this.set("error", why);
  }

  at(i) {
    if (i === undefined || i === this.word) return;
    this.word = i;
    this.tell.onWord(i);
  }

  /** Milliseconds for one unit of weight (about a letter). */
  unit(piece) {
    return 60000 / (paceOf(this.voiceKey()) * piece.rate * 6);
  }

  estimate(piece) {
    this.stopEstimate();
    const unit = this.unit(piece);
    this.estimator = setInterval(() => {
      if (this.sent[0] !== piece || piece.exact) return this.stopEstimate();
      const passed = (Date.now() - piece.started) / unit;
      let k = 0;
      while (k < piece.weights.length - 1 && piece.weights[k] <= passed) k += 1;
      return this.at(piece.words[k]);
    }, 70);
  }

  stopEstimate() {
    clearInterval(this.estimator);
    this.estimator = null;
  }
}

// ---- which voices there are ---------------------------------------------------------

/** The installed voices, the better ones first: [{ identifier, name, quality, language }]. */
export async function listVoices() {
  try {
    const voices = await Speech().getAvailableVoicesAsync();
    if (!Array.isArray(voices)) return [];
    const score = (v) => (v.quality === "Enhanced" ? 100 : 0) + (/enhanced|premium|neural|natural|network/i.test(v.name || "") ? 50 : 0) + (/^en/i.test(v.language || "") ? 10 : 0);
    return [...voices].sort((a, b) => score(b) - score(a));
  } catch {
    return [];
  }
}
