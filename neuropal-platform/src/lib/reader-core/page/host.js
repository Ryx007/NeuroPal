// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// The reading surface: page cards, chapter frames, turning from one chapter to
// the next, skim mode. The web app mounts it in a <div>; the phone apps load
// it as a small page of its own (native.html) and talk to it in JSON.
//
//   const view = new PageView(element, onEvent, options)
//   view.receive({ type: "open", chapters: 12, at: { chapter: 3, word: 41 } })
//
// Words are counted within their chapter here. The apps turn them into the
// shared positions (packages/reader: packPosition, or the section's first word).
//
// COMMANDS (receive)
//   open         { chapters, at: {chapter, word|anchor|last, flash?} }
//   chapter      { index, kind, … }         one chapter's content (chapter.js)
//   chapterError { index, message, action }  it couldn't be loaded
//   style        { settings, look: {colours, dark, warmth, fontFamily, reduceMotion}, fontCss?, insets: {top,bottom} }
//   go           { chapter, word|anchor|last, flash?: [start,end], reason? }
//   turn         { dir: 1|-1 }
//   skim         { on, top, bottom }        the page as a card between the bars
//   marks        { items: [{id, chapter, start, end, color, note: bool}] }
//   speak        { chapter, word, sentence?: [s,e], playing, follow }
//   hush         {}
//   ribbon       { on }                     the bookmark in the corner
//   ruler        { on } · line { by }       the reading ruler
//   find         { chapter, text, ref } · clear {} · focus {}
//   mathKit      { css }                    after the app has set renderMath
// EVENTS (onEvent)
//   need {chapter} · needMath {} · opened {chapter}
//   tokens {chapter, count, words?, kinds?, pids?, glue?, pageAnchors?}
//        EPUB: kinds "w" word, "img" picture, "eq" equation; glue = words that
//        go on the one before without a space ("un" + "likely")
//   quiet {chapter, ranges: [[s,e]…]}  count, but aren't read aloud (hidden text, note numbers)
//   page {chapter, page, pages, first, last, atStart, atEnd, words, reason}
//        reason: open | turn | go | voice | link | scroll | layout
//   tap {chapter, word, x, y, mouse, double?} · corner {} · leaveSkim {}
//        One tap always calls the controls. While the voice is open (between
//        speak and hush) two quick ones on a word come as one with double: true,
//        and a single one comes after the moment that takes: the voice goes
//        there. A mouse's click has no double; it moves the voice by itself.
//   select {chapter, start, end, text, box, done} | {none: true}
//   mark {id, chapter, box} · link {href, external, chapter} · jump {chapter, first}
//   key {key, shift} · pinch {scale, done} · haptic {kind} · found {ref, index, chapter}
//   bounds {dir}  the first or the last screen of the document · retry {chapter}
import { normalizeReaderSettings, pageLayout, warmColor } from "../index.js";
import { chapterDocument, frameStyle, randomNonce } from "./chapter.js";
import { FRAME_SOURCE } from "./frame-source.js";

const HOST_CSS = `
.np-stage { position: absolute; inset: 0; overflow: hidden; color-scheme: var(--np-scheme, light); background: var(--np-desk, transparent); contain: strict; -webkit-user-select: none; user-select: none; }
.np-card { position: absolute; inset: 0; background: var(--np-page, #fff); transform-origin: 50% 0; transition: transform .24s cubic-bezier(.2,.8,.2,1), border-radius .24s, box-shadow .24s; overflow: hidden; }
.np-strip { position: absolute; inset: 0; }
.np-frame { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; margin: 0; padding: 0; display: block; background: var(--np-page, #fff); }
.np-frame[data-off] { visibility: hidden; }
.np-frame[data-wait] { opacity: 0; }
.np-frame { transition: opacity .12s linear; }
.np-glass { position: absolute; inset: 0; display: none; touch-action: none; cursor: pointer; }
.np-skim .np-glass, .np-hold .np-glass { display: block; }
.np-skim .np-card { border-radius: 14px; box-shadow: 0 1px 3px rgb(0 0 0 / .28), 0 14px 38px rgb(0 0 0 / .26); }
.np-sliver { position: absolute; background: var(--np-page, #fff); border-radius: 14px; opacity: 0; transition: opacity .2s; pointer-events: none; }
.np-skim .np-sliver[data-on] { opacity: .62; }
.np-ribbon { position: absolute; top: 0; right: 18px; width: 20px; height: 34px; background: var(--np-accent, #1b5ea8); clip-path: polygon(0 0,100% 0,100% 100%,50% 76%,0 100%); transform: translateY(-100%); transition: transform .2s cubic-bezier(.2,.8,.2,1); pointer-events: none; }
.np-ribbon[data-on] { transform: none; }
.np-skeleton { position: absolute; inset: 0; display: none; pointer-events: none; }
.np-skeleton[data-on] { display: block; }
.np-skeleton i { position: absolute; height: .55em; border-radius: 999px; background: var(--np-dim, #999); opacity: .2; }
.np-error { position: absolute; inset: 0; display: none; align-items: center; justify-content: center; flex-direction: column; gap: 16px; padding: 32px; text-align: center; color: var(--np-text, #111); font: 500 17px/1.5 var(--np-ui-font, system-ui, sans-serif); }
.np-error[data-on] { display: flex; }
.np-error button { min-height: 48px; padding: 0 22px; border: 0; border-radius: var(--np-ui-radius, 12px); background: var(--np-accent, #1b5ea8); color: var(--np-accent-ink, #fff); font: 600 16px var(--np-ui-font, system-ui, sans-serif); }
.np-still .np-card, .np-still .np-ribbon, .np-still .np-sliver, .np-still .np-frame { transition: none; }
`;

const div = (cls, parent) => {
  const d = document.createElement("div");
  d.className = cls;
  if (parent) parent.appendChild(d);
  return d;
};

export class PageView {
  /**
   * @param {HTMLElement} el      positioned; the view fills it
   * @param {(event: object) => void} onEvent
   * @param {{ renderMath?: (tex: string, display: boolean) => string|null, mathCss?: string,
   *           labels?: {retry?: string, chapter?: (n: number) => string}, noHighlightApi?: boolean }} [options]
   */
  constructor(el, onEvent, options = {}) {
    this.el = el;
    this.emit = (type, m = {}) => onEvent({ type, ...m });
    this.options = options;
    this.renderMath = options.renderMath || null;
    this.mathCss = options.mathCss || "";
    this.payloads = new Map(); // chapter → content, a few of the latest
    this.asked = new Set();
    this.frames = new Map(); // chapter → {el, loaded, ready, at, atStart, atEnd}
    this.errors = new Map();
    this.count = 0;
    this.current = -1;
    this.target = null; // where to go once its chapter is there
    this.marks = [];
    this.settings = normalizeReaderSettings(null);
    this.look = { colours: {}, dark: false, warmth: 0, fontFamily: null, reduceMotion: false };
    this.fontCss = "";
    this.insets = { top: 0, bottom: 0 };
    this.rulerOn = false;
    this.skimming = null;
    this.voice = null;
    this.firstTap = null; // while the voice is open: is it one tap or two?
    this.turnedAt = -Infinity; // by hand
    this.busy = false;

    if (!document.getElementById("np-host-css")) {
      const st = document.createElement("style");
      st.id = "np-host-css";
      st.textContent = HOST_CSS;
      document.head.appendChild(st);
    }
    this.stage = div("np-stage", el);
    this.before = div("np-sliver", this.stage);
    this.after = div("np-sliver", this.stage);
    this.card = div("np-card", this.stage);
    this.strip = div("np-strip", this.card);
    this.skeleton = div("np-skeleton", this.card);
    this.skeleton.setAttribute("aria-hidden", "true");
    this.error = div("np-error", this.card);
    this.error.setAttribute("role", "alert");
    this.errorText = div("", this.error);
    this.errorButton = document.createElement("button");
    this.errorButton.type = "button";
    this.errorButton.addEventListener("click", () => this.retry());
    this.error.appendChild(this.errorButton);
    this.ribbon = div("np-ribbon", this.card);
    this.glass = div("np-glass", this.card);
    this.wireGlass();

    this.onMessage = (e) => this.fromFrame(e);
    window.addEventListener("message", this.onMessage);
    this.size = { w: el.clientWidth, h: el.clientHeight };
    this.observer = new ResizeObserver(() => this.resized());
    this.observer.observe(el);
  }

  destroy() {
    window.removeEventListener("message", this.onMessage);
    this.observer.disconnect();
    clearTimeout(this.resizeTimer);
    clearTimeout(this.waitTimer);
    clearTimeout(this.idleTimer);
    this.stage.remove();
    this.frames.clear();
  }

  // ---- commands ---------------------------------------------------------------

  receive(m) {
    const f = COMMANDS[m && m.type];
    if (f) f.call(this, m);
  }

  open(m) {
    for (const f of this.frames.values()) f.el.remove();
    this.frames.clear();
    this.payloads.clear();
    this.errors.clear();
    this.asked.clear();
    this.marks = [];
    this.voice = null;
    this.count = Math.max(1, m.chapters | 0);
    this.current = -1;
    this.go({ ...(m.at || { chapter: 0 }), reason: "open" });
  }

  chapter(m) {
    this.asked.delete(m.index);
    this.errors.delete(m.index);
    this.payloads.set(m.index, m);
    // Keep the neighbourhood, not the whole book.
    for (const k of [...this.payloads.keys()]) {
      if (this.payloads.size <= 6) break;
      if (Math.abs(k - (this.target ? this.target.chapter : this.current)) > 2) this.payloads.delete(k);
    }
    if (this.target && this.target.chapter === m.index) this.show();
    else if (Math.abs(m.index - this.current) === 1) this.frame(m.index);
  }

  chapterError(m) {
    this.asked.delete(m.index);
    this.errors.set(m.index, { message: String(m.message || "This chapter couldn’t be opened."), action: m.action });
    if (this.target && this.target.chapter === m.index) this.showError(m.index);
  }

  style(m) {
    if (m.settings) this.settings = normalizeReaderSettings(m.settings);
    if (m.look) this.look = { ...this.look, ...m.look };
    if (typeof m.fontCss === "string") this.fontCss = m.fontCss;
    if (m.insets) this.insets = { top: m.insets.top | 0, bottom: m.insets.bottom | 0 };
    const k = this.look.colours || {};
    const w = this.look.warmth || 0;
    const set = (name, v) => this.stage.style.setProperty(name, v || "");
    // The same as in the chapter's own page: where they differ a browser puts
    // white behind the chapter, and shows it until the words are drawn.
    set("--np-scheme", this.look.dark ? "dark" : "light");
    set("--np-page", warmColor(k.background || "#FFFFFF", w));
    set("--np-text", warmColor(k.text || "#1A1A1A", w));
    set("--np-dim", warmColor(k.dim || "#777777", w));
    set("--np-desk", k.desk || "");
    set("--np-accent", k.accent || "");
    set("--np-accent-ink", k.accentInk || "");
    this.stage.classList.toggle("np-still", !!this.look.reduceMotion || this.settings.turn === "none");
    this.relayout();
  }

  go(m) {
    const chapter = Math.min(this.count - 1, Math.max(0, m.chapter | 0));
    const at = { word: m.word, anchor: m.anchor, last: !!m.last, flash: m.flash };
    this.settleStrip();
    this.target = { chapter, at, reason: m.reason || "go", dir: 0 };
    this.show();
  }

  turn(m) {
    const f = this.frames.get(this.current);
    if (f && f.ready && !this.busy) this.post(f, { type: "turn", dir: m.dir });
  }

  skim(m) {
    this.skimming = m.on ? { top: m.top | 0, bottom: m.bottom | 0 } : null;
    this.placeCard();
  }

  setMarks(m) {
    this.marks = Array.isArray(m.items) ? m.items : [];
    for (const [i, f] of this.frames) if (f.ready) this.post(f, { type: "marks", items: this.marksOf(i) });
  }

  speak(m) {
    this.voice = m;
    // A word said before the app heard of a turn by hand doesn't take the page back.
    const follow = !!m.follow && performance.now() - this.turnedAt > 500;
    for (const [i, f] of this.frames) if (i !== m.chapter && f.ready) this.post(f, { type: "hush" });
    const f = this.frames.get(m.chapter);
    const say = { type: "speak", word: m.word, sentence: m.sentence, playing: !!m.playing, follow, show: this.settings.highlight };
    if (m.chapter === this.current && f && f.ready) this.post(f, say);
    else if (follow && (!this.target || this.target.chapter !== m.chapter)) this.go({ chapter: m.chapter, word: m.word, reason: "voice" });
    else if (f && f.ready) this.post(f, { ...say, follow: false });
  }

  tapped(m) {
    const first = this.firstTap;
    clearTimeout(first?.timer);
    this.firstTap = null;
    if (!this.voice || m.mouse || m.word < 0) return this.emit("tap", m);
    if (first && first.chapter === m.chapter && Math.hypot(m.x - first.x, m.y - first.y) < 40) return this.emit("tap", { ...m, double: true });
    const timer = setTimeout(() => {
      this.firstTap = null;
      this.emit("tap", m);
    }, 280);
    this.firstTap = { chapter: m.chapter, x: m.x, y: m.y, timer };
  }

  hush() {
    this.voice = null;
    for (const f of this.frames.values()) if (f.ready) this.post(f, { type: "hush" });
  }

  // ---- layout -----------------------------------------------------------------------

  layout() {
    const { w, h } = this.size;
    const l = pageLayout({ width: w, height: h, size: this.settings.size, margins: this.settings.margins, layout: this.settings.layout });
    // One column: sheets side by side, as wide as the screen. Two: the space
    // between the columns repeats between the screens.
    const gap = l.columns === 1 ? Math.max(l.gap, w - l.columnWidth) : l.gap;
    const margin = l.columns === 1 ? (w - l.columnWidth) / 2 : (w - 2 * l.columnWidth - gap) / 2;
    return {
      scroll: l.scroll,
      columns: l.columns,
      columnWidth: l.columnWidth,
      gap,
      margin,
      stride: l.columns * (l.columnWidth + gap),
      width: w,
      height: h,
      top: this.insets.top,
      bottom: this.insets.bottom,
      turn: this.look.reduceMotion ? "none" : this.settings.turn,
    };
  }

  resized() {
    const w = this.el.clientWidth;
    const h = this.el.clientHeight;
    if (!w || !h || (w === this.size.w && h === this.size.h)) return;
    this.size = { w, h };
    clearTimeout(this.resizeTimer);
    this.resizeTimer = setTimeout(() => this.relayout(), 50);
    this.placeCard();
  }

  relayout() {
    this.settleStrip();
    for (const [i, f] of this.frames) {
      if (!f.loaded) continue;
      this.dress(i, f);
    }
    this.placeCard();
  }

  /** Style and lay out one frame (and, the first time, go where it should be). */
  dress(i, f, at, reason) {
    const l = this.layout();
    const kind = this.payloads.get(i)?.kind || f.kind;
    // Beside two narrow columns the next screen's first one would show.
    const cut = !l.scroll && l.margin > l.gap ? Math.floor(l.margin - l.gap) : 0;
    f.el.style.clipPath = cut ? `inset(0 ${cut}px)` : "";
    this.post(f, { type: "apply", css: frameStyle(this.settings, this.look, l, kind), fontCss: this.fontCss, layout: l, ...(at ? { at, reason } : {}) });
  }

  placeCard() {
    const s = this.skimming;
    const { w, h } = this.size;
    this.stage.classList.toggle("np-skim", !!s);
    if (!s) {
      this.card.style.transform = "";
      return;
    }
    const room = Math.max(120, h - s.top - s.bottom);
    const k = Math.min(0.8, room / h);
    const y = s.top + (room - h * k) / 2;
    this.card.style.transform = `translateY(${y.toFixed(1)}px) scale(${k.toFixed(4)})`;
    const side = (w - w * k) / 2;
    const show = Math.max(0, side - 14);
    for (const [el, left] of [[this.before, show - w * k], [this.after, w - show]]) {
      el.style.cssText = `left:${left.toFixed(1)}px;top:${(y + h * k * 0.02).toFixed(1)}px;width:${(w * k).toFixed(1)}px;height:${(h * k * 0.96).toFixed(1)}px`;
    }
    this.slivers();
  }

  slivers() {
    const f = this.frames.get(this.current);
    const set = (el, on) => (on ? el.setAttribute("data-on", "") : el.removeAttribute("data-on"));
    set(this.before, f && !(this.current === 0 && f.atStart));
    set(this.after, f && !(this.current === this.count - 1 && f.atEnd));
  }

  // ---- chapters -------------------------------------------------------------------------

  ask(i) {
    if (i < 0 || i >= this.count || this.payloads.has(i) || this.asked.has(i)) return;
    this.asked.add(i);
    this.emit("need", { chapter: i });
  }

  /** The chapter's frame, made if its content is here. */
  frame(i) {
    const have = this.frames.get(i);
    if (have) return have;
    const c = this.payloads.get(i);
    if (!c) {
      this.ask(i);
      return null;
    }
    let payload = c;
    let math = false;
    if (c.kind === "text") {
      ({ payload, math } = this.typeset(c));
      if (math && !this.renderMath && !this.askedMath) {
        this.askedMath = true;
        // Not from in here: the answer may come at once, and this frame isn't made yet.
        queueMicrotask(() => this.emit("needMath"));
      }
    }
    const el = document.createElement("iframe");
    el.className = "np-frame";
    el.setAttribute("sandbox", "allow-scripts");
    el.setAttribute("title", c.title || (this.options.labels?.chapter ? this.options.labels.chapter(i + 1) : `Chapter ${i + 1}`));
    el.setAttribute("scrolling", this.settings.layout === "scroll" ? "auto" : "no");
    el.setAttribute("data-off", "");
    el.setAttribute("aria-hidden", "true");
    const f = { el, key: randomNonce(), kind: c.kind, loads: 0, loaded: false, ready: false, math, atStart: true, atEnd: false, first: 0, last: 0 };
    this.frames.set(i, f);
    // A chapter loads once. A second time means something in the book sent
    // its page elsewhere: that page is thrown out, whatever it is.
    el.addEventListener("load", () => {
      f.loads += 1;
      if (f.loads > 1 && this.frames.get(i) === f) this.replaced(i);
    });
    try {
      el.srcdoc = chapterDocument(payload, {
        parent: location.origin === "null" || location.protocol === "file:" ? "*" : location.origin,
        key: f.key,
        runtime: FRAME_SOURCE,
        mathCss: math && this.renderMath ? this.mathCss : "",
        noHighlightApi: this.options.noHighlightApi,
      });
    } catch (e) {
      this.frames.delete(i);
      this.chapterError({ index: i, message: e.message });
      return null;
    }
    this.strip.appendChild(el);
    return f;
  }

  replaced(i) {
    const f = this.frames.get(i);
    f.el.remove();
    this.frames.delete(i);
    this.errors.set(i, { message: "This chapter tried to open another page, so it was closed." });
    if (i === this.current || (this.target && this.target.chapter === i)) {
      this.target = this.target || { chapter: i, at: { word: f.first }, reason: "layout", dir: 0 };
      this.showError(i);
    }
  }

  /** Text chapters: TeX → markup, here where KaTeX is. */
  typeset(c) {
    let math = false;
    const one = (m, display) => {
      if (m.tex) math = true;
      const html = m.tex && this.renderMath ? this.renderMath(m.tex, display) : null;
      return { show: m.show || "", ...(html ? { html } : {}), ...(m.display ? { display: true } : {}) };
    };
    const blocks = (c.blocks || []).map((b) => {
      if (b.kind === "math") return { kind: "math", ...one(b, true) };
      return b.parts ? { ...b, parts: b.parts.map((p) => (typeof p === "string" ? p : one(p, !!p.display))) } : b;
    });
    return { payload: { ...c, blocks }, math };
  }

  /** KaTeX arrived: draw the chapters again that showed plain equations. */
  mathKit(m) {
    if (typeof m.css === "string") this.mathCss = m.css;
    if (m.renderMath) this.renderMath = m.renderMath;
    if (!this.renderMath) return;
    const here = this.frames.get(this.current);
    for (const [i, f] of [...this.frames]) {
      if (!f.math) continue;
      f.el.remove();
      this.frames.delete(i);
    }
    if (here && here.math && !this.target) this.target = { chapter: this.current, at: { word: here.first }, reason: "layout", dir: 0 };
    // The chapter we are on the way to can be among them: at the start it always
    // is, and nothing else is on the screen then.
    if (!this.target) this.idle();
    else if (!this.frames.has(this.target.chapter)) this.show();
  }

  show() {
    const t = this.target;
    if (!t) return;
    const f = this.frame(t.chapter);
    if (!f) {
      if (this.errors.has(t.chapter)) this.showError(t.chapter);
      else this.wait();
      return;
    }
    if (!f.loaded) {
      this.wait();
      return;
    }
    this.hideError();
    if (f.ready) this.post(f, { type: "place", at: t.at, reason: t.reason });
    else this.dress(t.chapter, f, t.at, t.reason);
    // Its next "page" message puts it on the screen (arrived).
    f.arriving = true;
  }

  wait() {
    clearTimeout(this.waitTimer);
    this.hideError();
    this.waitTimer = setTimeout(() => {
      this.drawSkeleton();
      this.skeleton.setAttribute("data-on", "");
      const f = this.frames.get(this.current);
      if (f && this.target && this.target.chapter !== this.current) f.el.setAttribute("data-wait", "");
    }, 140);
  }

  drawSkeleton() {
    const l = this.layout();
    this.skeleton.textContent = "";
    const line = this.settings.size * this.settings.lineHeight;
    const n = Math.floor((l.height - l.top - l.bottom) / line) - 1;
    for (let c = 0; c < l.columns; c++) {
      for (let i = 0; i < n; i++) {
        if (i % 6 === 5) continue;
        const b = document.createElement("i");
        const short = i % 6 === 4;
        b.style.cssText = `left:${l.margin + c * (l.columnWidth + l.gap)}px;top:${l.top + (i + 0.35) * line}px;width:${l.columnWidth * (short ? 0.46 : 1 - ((i * 7) % 5) / 60)}px;font-size:${this.settings.size}px`;
        this.skeleton.appendChild(b);
      }
    }
  }

  showError(i) {
    clearTimeout(this.waitTimer);
    this.skeleton.removeAttribute("data-on");
    const e = this.errors.get(i);
    this.errorText.textContent = e.message;
    this.errorButton.textContent = e.action || this.options.labels?.retry || "Try again";
    this.error.setAttribute("data-on", "");
    this.failed = i;
  }
  hideError() {
    this.error.removeAttribute("data-on");
  }
  retry() {
    const i = this.failed;
    this.errors.delete(i);
    this.asked.add(i);
    this.hideError();
    this.wait();
    this.emit("retry", { chapter: i });
  }

  /** A frame is laid out where the target wanted it: make it the current one. */
  arrived(i) {
    const f = this.frames.get(i);
    clearTimeout(this.waitTimer);
    this.skeleton.removeAttribute("data-on");
    this.target = null;
    f.arriving = false;
    this.current = i;
    for (const [k, g] of this.frames) this.stand(g, k === i);
    f.el.style.transform = "";
    this.idle();
  }

  stand(g, on) {
    g.el.removeAttribute("data-wait");
    if (on) {
      g.el.removeAttribute("data-off");
      g.el.removeAttribute("aria-hidden");
    } else {
      g.el.setAttribute("data-off", "");
      g.el.setAttribute("aria-hidden", "true");
      g.el.style.transform = "";
    }
  }

  /** With the page up, get its neighbours ready and let go of the rest. */
  idle() {
    clearTimeout(this.idleTimer);
    this.idleTimer = setTimeout(() => {
      if (this.current < 0 || this.target) return;
      for (const [k, g] of [...this.frames]) {
        if (Math.abs(k - this.current) > 1) {
          g.el.remove();
          this.frames.delete(k);
        }
      }
      for (const k of [this.current + 1, this.current - 1]) if (k >= 0 && k < this.count) this.frame(k);
    }, 120);
  }

  // ---- from one chapter to the next -----------------------------------------------------------

  /** dir 1: into the next chapter's first screen; -1: the one before's last. */
  cross(dir, fromX = 0) {
    this.turnedAt = performance.now();
    const to = this.current + dir;
    if (to < 0 || to >= this.count) {
      this.slideBack(fromX);
      this.emit("bounds", { dir });
      return;
    }
    const f = this.frames.get(to);
    const at = dir > 0 ? { word: 0 } : { last: true };
    if (!f || !f.ready) {
      this.slideBack(fromX);
      this.target = { chapter: to, at, reason: "turn", dir };
      this.show();
      return;
    }
    const here = this.frames.get(this.current);
    const w = this.size.w;
    this.post(f, { type: "place", at, reason: "turn" });
    f.arriving = false;
    this.current = to;
    const style = this.layout().turn;
    if (style !== "slide" || this.settings.layout === "scroll") {
      for (const [k, g] of this.frames) this.stand(g, k === to);
      this.idle();
      return;
    }
    this.busy = true;
    f.el.removeAttribute("data-off");
    f.el.removeAttribute("aria-hidden");
    if (here) here.el.setAttribute("aria-hidden", "true");
    this.slide(fromX, -dir * w, (x) => {
      if (here) here.el.style.transform = `translateX(${x}px)`;
      f.el.style.transform = `translateX(${x + dir * w}px)`;
    }, () => {
      this.busy = false;
      for (const [k, g] of this.frames) this.stand(g, k === to);
      f.el.style.transform = "";
      this.idle();
    });
  }

  slide(from, to, draw, done) {
    cancelAnimationFrame(this.sliding);
    this.finishSlide = done;
    const t0 = performance.now();
    const ms = Math.abs(to - from) < 2 ? 0 : 190 + 70 * Math.min(1, Math.abs(to - from) / this.size.w);
    const step = (now) => {
      const t = ms ? Math.min(1, Math.max(0, (now - t0) / ms)) : 1;
      draw(from + (to - from) * (1 - Math.pow(1 - t, 3)));
      if (t < 1) this.sliding = requestAnimationFrame(step);
      else {
        this.sliding = 0;
        this.finishSlide = null;
        done();
      }
    };
    draw(from);
    this.sliding = requestAnimationFrame(step);
  }
  settleStrip() {
    if (!this.finishSlide) return;
    cancelAnimationFrame(this.sliding);
    const done = this.finishSlide;
    this.finishSlide = null;
    this.sliding = 0;
    done();
  }

  pull(dx, dir) {
    if (this.busy) return;
    const here = this.frames.get(this.current);
    if (!here) return;
    const to = this.current + dir;
    const f = dir ? this.frames.get(to) : null;
    if (this.layout().turn !== "slide") return;
    if (this.pulling && this.pulling !== f) this.stand(this.pulling, false);
    this.pulling = f && f.ready ? f : null;
    if (this.pulling) {
      if (f.pulledTo !== dir) {
        f.pulledTo = dir;
        this.post(f, { type: "place", at: dir > 0 ? { word: 0 } : { last: true }, reason: "layout" });
      }
      here.el.style.transform = `translateX(${dx}px)`;
      f.el.removeAttribute("data-off");
      f.el.style.transform = `translateX(${dx + dir * this.size.w}px)`;
    } else {
      // Nothing beyond, or not loaded yet: give a little, then hold.
      here.el.style.transform = `translateX(${Math.sign(dx) * 26 * (1 - Math.exp(-Math.abs(dx) / 90))}px)`;
    }
    this.pulledX = dx;
  }

  pullEnd(dir, commit) {
    const x = this.pulling ? this.pulledX || 0 : 0;
    const f = this.pulling;
    if (f) f.pulledTo = 0;
    this.pulling = null;
    if (commit) this.cross(dir, x);
    else this.slideBack(x, f, dir);
  }

  slideBack(x, f, dir) {
    const here = this.frames.get(this.current);
    if (!here) return;
    if (!x) {
      here.el.style.transform = "";
      return;
    }
    this.busy = true;
    this.slide(x, 0, (v) => {
      here.el.style.transform = `translateX(${v}px)`;
      if (f) f.el.style.transform = `translateX(${v + dir * this.size.w}px)`;
    }, () => {
      this.busy = false;
      here.el.style.transform = "";
      if (f) this.stand(f, false);
    });
  }

  /** Skim mode: a clear pane over the card. A tap leaves, a swipe turns. */
  wireGlass() {
    let p = null;
    const frame = () => this.frames.get(this.current);
    this.glass.addEventListener("pointerdown", (e) => {
      p = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), moved: false };
      this.glass.setPointerCapture(e.pointerId);
    });
    this.glass.addEventListener("pointermove", (e) => {
      if (!p || p.id !== e.pointerId) return;
      const dx = e.clientX - p.x;
      if (!p.moved && Math.abs(dx) < 9) return;
      p.moved = true;
      const f = frame();
      if (f && f.ready) this.post(f, { type: "drag", dx: dx / this.scale() });
    });
    const up = (e) => {
      if (!p || p.id !== e.pointerId) return;
      const dx = e.clientX - p.x;
      const quick = performance.now() - p.t < 260 && Math.abs(dx) > 24;
      const f = frame();
      if (p.moved && f && f.ready) this.post(f, { type: "drag", dx: dx / this.scale(), end: true, commit: e.type === "pointerup" && (quick || Math.abs(dx) > this.size.w * 0.18) });
      else if (e.type === "pointerup") {
        // The tap's click is still to come, and goes to whatever is there then:
        // the glass stays for it, or the page below takes it for a second tap.
        this.stage.classList.add("np-hold");
        clearTimeout(this.holdTimer);
        this.holdTimer = setTimeout(letGo, 400);
        this.emit("leaveSkim");
      }
      p = null;
    };
    const letGo = () => this.stage.classList.remove("np-hold");
    // (no click, nothing to wait for: see frame.js)
    const end = (e) => {
      if (!e.cancelable) return;
      e.preventDefault();
      letGo();
    };
    this.glass.addEventListener("touchend", end, { passive: false });
    this.glass.addEventListener("pointerup", up);
    this.glass.addEventListener("pointercancel", up);
    this.glass.addEventListener("click", letGo);
  }
  scale() {
    const m = /scale\(([\d.]+)\)/.exec(this.card.style.transform);
    return m ? parseFloat(m[1]) : 1;
  }

  // ---- messages -----------------------------------------------------------------------------------

  post(f, m) {
    f.el.contentWindow?.postMessage({ __nph: m }, "*");
  }

  marksOf(i) {
    return this.marks.filter((m) => m.chapter === i).map(({ id, start, end, color, note }) => ({ id, start, end, color, note: !!note }));
  }

  fromFrame(e) {
    const m = e.data && e.data.__npf;
    if (!m || typeof m.type !== "string") return;
    let i = -1;
    let f = null;
    for (const [k, g] of this.frames) {
      if (g.el.contentWindow === e.source) {
        i = k;
        f = g;
      }
    }
    if (!f || e.data.key !== f.key) return;
    m.chapter = i;
    const here = i === this.current;
    switch (m.type) {
      case "loaded": {
        f.loaded = true;
        if (this.target && this.target.chapter === i) this.show();
        else this.dress(i, f, i < this.current ? { last: true } : { word: 0 }, "layout");
        break;
      }
      case "ready":
        f.ready = true;
        this.post(f, { type: "marks", items: this.marksOf(i) });
        if (this.rulerOn) this.post(f, { type: "ruler", on: true });
        if (this.voice && this.voice.chapter === i) this.speak({ ...this.voice, follow: false });
        break;
      case "tokens":
        f.count = m.count;
        this.emit("tokens", m);
        break;
      case "page": {
        f.first = m.first;
        f.last = m.last;
        f.atStart = m.atStart;
        f.atEnd = m.atEnd;
        const landing = f.arriving && this.target && this.target.chapter === i;
        if (landing) this.arrived(i);
        if (landing || here) {
          if (m.reason === "turn") this.turnedAt = performance.now();
          this.slivers();
          this.emit("page", m);
        }
        break;
      }
      case "edge":
        if (here && !this.busy) this.cross(m.dir);
        break;
      case "pull":
        if (here) this.pull(m.dx, m.dir);
        break;
      case "pullEnd":
        if (here) this.pullEnd(m.dir, m.commit);
        break;
      case "tap":
        if (here) this.tapped(m);
        break;
      case "corner":
      case "select":
      case "mark":
      case "link":
      case "jump":
      case "key":
      case "pinch":
      case "haptic":
        if (here) this.emit(m.type, m);
        break;
      case "found":
      case "quiet":
        this.emit(m.type, m);
        break;
      default:
    }
  }
}

const COMMANDS = {
  open: PageView.prototype.open,
  chapter: PageView.prototype.chapter,
  chapterError: PageView.prototype.chapterError,
  style: PageView.prototype.style,
  go: PageView.prototype.go,
  turn: PageView.prototype.turn,
  skim: PageView.prototype.skim,
  marks: PageView.prototype.setMarks,
  speak: PageView.prototype.speak,
  hush: PageView.prototype.hush,
  mathKit: PageView.prototype.mathKit,
  ribbon(m) {
    if (m.on) this.ribbon.setAttribute("data-on", "");
    else this.ribbon.removeAttribute("data-on");
  },
  ruler(m) {
    this.rulerOn = !!m.on;
    for (const f of this.frames.values()) if (f.ready) this.post(f, { type: "ruler", on: this.rulerOn });
  },
  line(m) {
    const f = this.frames.get(this.current);
    if (f) this.post(f, { type: "line", by: m.by });
  },
  find(m) {
    const f = this.frames.get(m.chapter);
    if (f && f.loaded) this.post(f, { type: "find", text: m.text, ref: m.ref });
    else this.emit("found", { chapter: m.chapter, ref: m.ref, index: -1, missing: true });
  },
  clear() {
    for (const f of this.frames.values()) if (f.loaded) this.post(f, { type: "clear" });
  },
  focus() {
    const f = this.frames.get(this.current);
    if (f) {
      f.el.focus({ preventScroll: true });
      this.post(f, { type: "focus" });
    }
  },
};
