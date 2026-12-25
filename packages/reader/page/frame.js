// The runtime inside one chapter's page (an iframe the host page makes; see
// host.js for the messages). It numbers the words, lays the chapter out in
// screens, and handles touch, selection and highlighting.
//
// Runs as a classic script in a sandboxed document whose policy lets nothing
// else run. It must never contain a closing script tag. frame-source.js is
// generated from this file: node packages/reader/scripts/sync.js
(function () {
  "use strict";
  // Data, not code: this script's text never changes, so an app's own content
  // policy can allow it by its hash (FRAME_HASH in frame-source.js).
  const CONFIG = document.getElementById("np-config");
  const CFG = JSON.parse(CONFIG.textContent);
  CONFIG.remove();
  const PARENT = CFG.parent || "*";
  const TEXT = CFG.kind === "text";
  const root = document.documentElement;

  /** @type {{node?:Text,start?:number,end?:number,el?:Element}[]} */
  const TOKENS = [];
  const PIDS = []; // paragraph ordinal per word
  const NODE_FIRST = new Map(); // text node → its first word
  const EL_TOKEN = new Map(); // picture or equation → its word
  let L = { scroll: false, stride: 1, margin: 0, gap: 0, width: 1, height: 1, turn: "slide", rtl: false };
  let page = 0;
  let pages = 1;
  let ready = false;
  let anchorWord = -1; // the word the person last went to, or the first of the page they turned to
  let aim = -1; // where goWord is going; report() makes it the anchor once it is on the screen

  function send(m) {
    m.chapter = CFG.chapter;
    try {
      // The key proves it is this page that speaks, not one that took its place.
      window.parent.postMessage({ __npf: m, key: CFG.key }, PARENT);
    } catch (e) {
      /* the host is going away */
    }
  }

  // ---- words ----------------------------------------------------------------

  const BLOCK = /^(P|DIV|LI|H1|H2|H3|H4|H5|H6|BLOCKQUOTE|FIGCAPTION|TD|TH|DT|DD|PRE|SECTION|ARTICLE|ASIDE)$/;
  function blockOf(node) {
    let el = node.nodeType === 1 ? node : node.parentElement;
    while (el && !BLOCK.test(el.tagName.toUpperCase())) el = el.parentElement;
    return el || document.body;
  }

  // WebKit (iOS 26) colours no word that lies in a nameless box: loose text
  // beside a block, like a list item with a list in it, or a heading with the
  // room chapter.js keeps under it. An element of its own helps.
  const HOLDS = /^(P|DIV|UL|OL|LI|DL|TABLE|FIGURE|BLOCKQUOTE|PRE|HR|H[1-6]|SECTION|ARTICLE|ASIDE|HEADER|FOOTER)$/;
  function holdText() {
    const mixed = new Map();
    const loose = [];
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      const el = n.parentElement;
      if (!/\S/.test(n.nodeValue)) continue;
      if (!mixed.has(el)) mixed.set(el, /^H[1-6]$/i.test(el.tagName) || [...el.children].some((c) => HOLDS.test(c.tagName.toUpperCase())));
      if (mixed.get(el)) loose.push(n);
    }
    for (const n of loose) {
      const own = document.createElement("span");
      n.replaceWith(own);
      own.appendChild(n);
    }
  }

  // The rule every app (and the server, epubWords.js) counts words by: runs of
  // non-space per text node, and one word per picture (img, svg) or equation
  // (math; in text documents an atom).
  function tokenize() {
    const words = [];
    const kinds = [];
    const glue = []; // words that go on the one before without a space: "un" + "likely"
    let lastBlock = null;
    let pid = -1;
    let open = false; // the text just before ended in the middle of a word
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, {
      acceptNode(n) {
        if (n.nodeType === 1) {
          const t = n.tagName.toUpperCase();
          if (t === "SCRIPT" || t === "STYLE" || t === "NOSCRIPT" || t === "TEMPLATE" || n.hasAttribute("data-np-ui")) return NodeFilter.FILTER_REJECT;
          if (t === "IMG" || t === "BR" || (TEXT ? n.hasAttribute("data-np-atom") : t === "MATH" || t === "SVG")) return NodeFilter.FILTER_ACCEPT;
          return NodeFilter.FILTER_SKIP;
        }
        return NodeFilter.FILTER_ACCEPT;
      },
    });
    let n;
    while ((n = walker.nextNode())) {
      if (n.nodeType === 1 && n.tagName.toUpperCase() === "BR") {
        open = false;
        continue;
      }
      if (n.nodeType === 3 && !/\S/.test(n.nodeValue)) {
        open = false;
        continue;
      }
      const block = blockOf(n);
      if (block !== lastBlock) {
        lastBlock = block;
        pid += 1;
        open = false;
      }
      if (n.nodeType === 1) {
        const t = n.tagName.toUpperCase();
        const atom = t !== "IMG";
        const eq = TEXT ? atom : t === "MATH" || /math/i.test(n.getAttribute("class") || "");
        if (eq && !TEXT) n.setAttribute("data-np-math", "");
        open = false;
        EL_TOKEN.set(n, TOKENS.length);
        TOKENS.push({ el: n });
        PIDS.push(pid);
        words.push(eq ? "[equation]" : "[image]");
        kinds.push(eq ? "eq" : "img");
        if (atom) {
          let last = n;
          while (last.lastChild) last = last.lastChild;
          walker.currentNode = last;
        }
        continue;
      }
      NODE_FIRST.set(n, TOKENS.length);
      const re = /\S+/g;
      let m;
      while ((m = re.exec(n.nodeValue))) {
        TOKENS.push({ node: n, start: m.index, end: m.index + m[0].length });
        PIDS.push(pid);
        if (open && m.index === 0) glue.push(words.length);
        words.push(m[0]);
        kinds.push("w");
      }
      open = /\S$/.test(n.nodeValue);
    }
    if (TEXT) {
      send({ type: "tokens", count: TOKENS.length });
      return;
    }
    const pageAnchors = [];
    for (const a of CFG.anchors || []) {
      const el = a.anchor ? document.getElementById(a.anchor) : null;
      const index = el ? firstTokenAtOrAfter(el) : 0;
      if (index >= 0) pageAnchors.push({ page: a.page, index });
    }
    send({ type: "tokens", count: TOKENS.length, words, kinds, pids: PIDS, glue, pageAnchors });
  }

  // Words that count but aren't read aloud: text the book hides, and the
  // little numbers that point to notes.
  function quiet() {
    const ranges = [];
    const known = new Map();
    const silent = (el) => {
      let v = known.get(el);
      if (v === undefined) {
        const drawn = el.checkVisibility ? el.checkVisibility({ visibilityProperty: true }) : el.getClientRects().length > 0;
        const type = el.getAttribute("epub:type") || "";
        const note = /(?:^|\s)noteref(?:\s|$)/.test(type) || el.getAttribute("role") === "doc-noteref" || (el.tagName.toUpperCase() === "A" && el.closest("sup") !== null) || (el.tagName.toUpperCase() === "SUP" && el.closest("a[href]") !== null);
        v = !drawn || note || (el.parentElement !== null && el !== document.body && !/^(P|DIV|LI|SECTION|BODY)$/i.test(el.tagName) && silent(el.parentElement));
        known.set(el, v);
      }
      return v;
    };
    TOKENS.forEach((t, i) => {
      if (!silent(t.el || t.node.parentElement)) return;
      const last = ranges[ranges.length - 1];
      if (last && last[1] === i - 1) last[1] = i;
      else ranges.push([i, i]);
    });
    if (ranges.length) send({ type: "quiet", ranges });
  }

  function firstTokenAtOrAfter(el) {
    // Words are in document order: halve the list.
    let lo = 0;
    let hi = TOKENS.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      const node = TOKENS[mid].node || TOKENS[mid].el;
      const rel = el.compareDocumentPosition(node);
      const after = node === el || rel & Node.DOCUMENT_POSITION_CONTAINED_BY || rel & Node.DOCUMENT_POSITION_FOLLOWING;
      if (after) hi = mid;
      else lo = mid + 1;
    }
    return lo < TOKENS.length ? lo : -1;
  }

  function rangeOf(s, e) {
    const a = TOKENS[s];
    const b = TOKENS[e];
    if (!a || !b) return null;
    const r = document.createRange();
    try {
      if (a.el) r.setStartBefore(a.el);
      else r.setStart(a.node, a.start);
      if (b.el) r.setEndAfter(b.el);
      else r.setEnd(b.node, b.end);
    } catch (x) {
      return null;
    }
    return r;
  }

  /** The word's first box, in the frame's viewport. Null when it isn't drawn. */
  function rectOf(i) {
    const t = TOKENS[i];
    if (!t) return null;
    let box;
    if (t.el) box = t.el.getClientRects()[0] || t.el.getBoundingClientRect();
    else {
      const r = rangeOf(i, i);
      box = r && (r.getClientRects()[0] || null);
    }
    return box && (box.width || box.height) ? box : null;
  }

  // ---- screens --------------------------------------------------------------

  const maxPage = () => pages - 1;
  const sign = () => (L.rtl ? -1 : 1);
  const scrollerX = () => window.pageXOffset * sign();

  function pageOfRect(box) {
    if (L.scroll) return Math.max(0, Math.floor((box.top + window.pageYOffset) / Math.max(1, L.height)));
    const x = L.rtl ? L.width - box.right + scrollerX() : box.left + scrollerX();
    return Math.max(0, Math.floor((x - L.margin + L.gap / 2) / L.stride));
  }

  function pageOf(i) {
    // A word that isn't drawn counts with the nearest one that is.
    for (let d = 0; d < 400; d++) {
      const a = i - d >= 0 ? rectOf(i - d) : null;
      if (a) return pageOfRect(a);
      const b = d && i + d < TOKENS.length ? rectOf(i + d) : null;
      if (b) return pageOfRect(b);
    }
    return 0;
  }

  function firstWordOn(p) {
    let lo = 0;
    let hi = TOKENS.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (pageOf(mid) >= p) hi = mid;
      else lo = mid + 1;
    }
    return lo;
  }

  const pad = document.createElement("i");
  pad.id = "np-pad";
  pad.setAttribute("data-np-ui", "");
  pad.setAttribute("aria-hidden", "true");
  const end = document.createElement("div");
  end.id = "np-end";
  end.setAttribute("data-np-ui", "");
  end.setAttribute("aria-hidden", "true");

  function measure() {
    if (L.scroll) {
      pages = Math.max(1, Math.ceil((root.scrollHeight - 2) / Math.max(1, L.height)));
      return;
    }
    pad.style.display = "none";
    const box = end.getClientRects()[0] || end.getBoundingClientRect();
    let n = pageOfRect(box);
    // A chapter that ends in a picture or a table can reach past the marker.
    const last = TOKENS.length ? pageOf(TOKENS.length - 1) : 0;
    n = Math.max(n, last);
    pages = n + 1;
    // Room to scroll to the last screen exactly.
    pad.style.display = "block";
    pad.style[L.rtl ? "right" : "left"] = `${pages * L.stride + Math.max(0, L.width - L.stride) - 1}px`;
    pad.style[L.rtl ? "left" : "right"] = "auto";
  }

  let moving = 0;
  let ownScrollUntil = 0;
  function setX(x) {
    ownScrollUntil = performance.now() + 150;
    window.scrollTo(x * sign(), 0);
  }
  function setY(y, smooth) {
    ownScrollUntil = performance.now() + (smooth ? 900 : 150);
    window.scrollTo({ top: Math.max(0, y), left: 0, behavior: smooth && L.turn === "slide" ? "smooth" : "auto" });
  }

  const ease = (t) => 1 - Math.pow(1 - t, 3);
  function glide(from, to, ms, done) {
    cancelAnimationFrame(moving);
    if (ms <= 0 || from === to) {
      setX(to);
      if (done) done();
      return;
    }
    const t0 = performance.now();
    const step = (now) => {
      const t = Math.min(1, Math.max(0, (now - t0) / ms));
      setX(from + (to - from) * ease(t));
      if (t < 1) moving = requestAnimationFrame(step);
      else {
        moving = 0;
        if (done) done();
      }
    };
    moving = requestAnimationFrame(step);
  }

  let told = "";
  /** Tell the host what is on screen now. */
  function report(reason) {
    if (!ready) return;
    let first;
    let last;
    if (L.scroll) {
      const top = 0;
      const bottom = L.height;
      first = wordAtY(top + 4);
      last = Math.max(first, wordAtY(bottom - 4));
      page = Math.min(maxPage(), Math.max(0, Math.round(window.pageYOffset / Math.max(1, L.height))));
    } else {
      first = Math.min(firstWordOn(page), Math.max(0, TOKENS.length - 1));
      last = Math.max(first, firstWordOn(page + 1) - 1);
    }
    const atEnd = L.scroll ? window.pageYOffset + L.height >= root.scrollHeight - 4 : page >= maxPage();
    const key = [page, pages, first, last, atEnd].join();
    if (reason === "scroll" && key === told) return;
    told = key;
    if (reason !== "layout" && reason !== "asked") {
      anchorWord = aim >= first && aim <= last ? aim : first;
      aim = -1;
    }
    send({ type: "page", page, pages, first, last, atStart: L.scroll ? window.pageYOffset < 4 : page === 0, atEnd, words: TOKENS.length, reason });
    if (ruler.on && ruler.page !== page) placeRuler(0);
  }

  function wordAtY(y) {
    // Scroll layout: the first word whose bottom is below y.
    let lo = 0;
    let hi = Math.max(0, TOKENS.length - 1);
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      const box = rectOf(mid) || rectOf(Math.min(hi, mid + 1));
      if (!box || box.bottom > y) hi = mid;
      else lo = mid + 1;
    }
    return lo;
  }

  /** @param how "turn" animates; anything else jumps */
  function goPage(p, reason, how) {
    const to = Math.min(maxPage(), Math.max(0, p));
    const changed = to !== page;
    page = to;
    if (L.scroll) {
      setY(to * L.height, how === "turn");
      report(reason);
      return;
    }
    const x = to * L.stride;
    const fade = how === "turn" && L.turn === "fade" && changed;
    if (fade) {
      document.body.style.transition = "opacity 90ms linear";
      document.body.style.opacity = "0";
      setTimeout(() => {
        setX(x);
        document.body.style.transition = "opacity 140ms linear";
        document.body.style.opacity = "1";
      }, 95);
    } else {
      const from = scrollerX();
      const far = Math.abs(from - x) > L.stride * 1.6;
      glide(from, x, how === "turn" && L.turn === "slide" && !far ? 180 + 80 * Math.min(1, Math.abs(from - x) / L.stride) : 0);
    }
    report(reason);
  }

  function goWord(i, reason, how) {
    if (!TOKENS.length) return goPage(0, reason, how);
    const at = Math.min(TOKENS.length - 1, Math.max(0, i));
    aim = reason === "layout" ? -1 : at;
    if (L.scroll) {
      const box = rectOf(at);
      if (box) setY(window.pageYOffset + box.top - (reason === "voice" ? L.height * 0.3 : L.top + 8), how === "turn");
      report(reason);
      return undefined;
    }
    return goPage(pageOf(at), reason, how);
  }

  function goAnchor(id, reason) {
    const el = id ? document.getElementById(id) || document.getElementsByName(id)[0] : null;
    if (!el) return goPage(0, reason);
    const i = firstTokenAtOrAfter(el);
    return i >= 0 ? goWord(i, reason) : goPage(maxPage(), reason);
  }

  function turn(dir) {
    if (L.scroll) {
      const y = window.pageYOffset;
      if (dir > 0 && y + L.height >= root.scrollHeight - 4) return send({ type: "edge", dir });
      if (dir < 0 && y < 4) return send({ type: "edge", dir });
      lastUserScroll = performance.now(); // by a key or a button, as by hand: the voice doesn't scroll back
      setY(y + dir * L.height * 0.88, true);
      return undefined;
    }
    if (page + dir < 0 || page + dir > maxPage()) return send({ type: "edge", dir });
    return goPage(page + dir, "turn", "turn");
  }

  // The browser scrolls by itself for keyboard focus, find-in-page and screen
  // readers: follow it, on a whole screen.
  let settle = 0;
  window.addEventListener(
    "scroll",
    () => {
      const now = performance.now();
      if (L.scroll && now >= ownScrollUntil) lastUserScroll = now;
      clearTimeout(settle);
      settle = setTimeout(settled, Math.max(90, ownScrollUntil - now + 20));
    },
    { passive: true },
  );
  function settled() {
    if (moving || drag || !ready) return;
    if (!L.scroll) {
      const x = scrollerX();
      if (Math.abs(x - page * L.stride) < 1.5) return;
      page = Math.min(maxPage(), Math.max(0, Math.round(x / L.stride)));
      setX(page * L.stride);
    }
    report("scroll");
  }
  let lastUserScroll = -1e9;

  // ---- the look ---------------------------------------------------------------

  // Type doesn't stay in the style sheet: WebKit throws away what a sheet's
  // @font-face is loading when any style changes meanwhile, and never asks for
  // it again: the page then stays in the system's type (seen on iOS 26).
  // The reading type is made from its bytes, so the first layout has it
  // already; the many faces of the equations load when they are needed.
  const FACE = /@font-face\s*\{([^{}]*)\}/g;
  function facesIn(css, atOnce) {
    const faces = [];
    for (const [, body] of css.matchAll(FACE)) {
      const data = /url\(\s*["']?data:[^,;)]*(?:;[^,;)]*)*;base64,([A-Za-z0-9+/=]+)/.exec(body);
      if (!data) continue;
      const rest = body.replace(data[1], "");
      const get = (name) => (new RegExp(`(?:^|;)\\s*${name}\\s*:\\s*([^;]+)`).exec(rest) || ["", ""])[1].trim();
      try {
        const source = atOnce ? Uint8Array.from(atob(data[1]), (c) => c.charCodeAt(0)) : `url(data:font/woff2;base64,${data[1]})`;
        const face = new FontFace(get("font-family").replace(/["']/g, ""), source, {
          style: get("font-style") || "normal",
          weight: get("font-weight") || "400",
          unicodeRange: get("unicode-range") || "U+0-10FFFF",
        });
        document.fonts.add(face);
        faces.push(face);
      } catch (e) {
        /* not a font: the next in the list is used */
      }
    }
    return faces;
  }

  const math = document.getElementById("np-mathcss");
  if (math) {
    facesIn(math.textContent, false);
    const own = document.createElement("style");
    own.textContent = math.textContent.replace(FACE, "");
    math.replaceWith(own);
  }

  let type = { css: "", faces: [] };
  function setType(css) {
    if (css === type.css) return;
    for (const f of type.faces) document.fonts.delete(f);
    type = { css, faces: facesIn(css, true) };
  }

  let relayout = 0;
  function apply(m) {
    // Keep the word the person last went to in view. Not the first word on
    // the screen: that one drifts a little with every change of size.
    const keep = ready ? anchorWord : -1;
    if (typeof m.css === "string") document.getElementById("np-style").textContent = m.css;
    if (typeof m.fontCss === "string") setType(m.fontCss);
    if (m.layout) L = m.layout;
    L.rtl = !L.scroll && getComputedStyle(document.body).direction === "rtl";
    const show = () => {
      fitMath();
      fitTables();
      measure();
      const first = !ready;
      ready = true;
      if (m.at) place(m.at, m.reason || "open");
      else if (keep >= 0) goWord(keep, "layout");
      else goPage(page, "layout");
      paintMarks();
      drawSelection();
      if (sel) tellSelection(true); // the words are somewhere else now
      placeRuler();
      if (first) send({ type: "ready" });
    };
    show();
    // Type that arrives later moves the words.
    const id = ++relayout;
    if (document.fonts && document.fonts.status !== "loaded") {
      document.fonts.ready.then(() => {
        if (id === relayout) refit();
      });
    }
  }

  // An equation wider than the column gets smaller type instead of being cut;
  // a picture that takes up much of a page stands by itself, not on a line.
  function fitMath() {
    for (const el of document.querySelectorAll("img, svg, video")) {
      if (el.hasAttribute("data-np-big") || el.hasAttribute("data-np-math") || el.parentElement.closest("svg, .np-math")) continue;
      if (el.getBoundingClientRect().height > (L.height - L.top - L.bottom) * 0.4) el.setAttribute("data-np-big", "");
    }
    const wide = [];
    const all = document.querySelectorAll(".np-display");
    for (const el of all) el.style.fontSize = "";
    for (const el of all) if (el.scrollWidth > el.clientWidth + 1) wide.push([el, el.clientWidth / el.scrollWidth]);
    for (const [el, k] of wide) el.style.fontSize = `${Math.max(0.42, k * 0.97).toFixed(3)}em`;
  }

  // A table wider than the column would lie over the next pages. It gets smaller
  // type; if that isn't enough its words may break; and what can't break (formulas)
  // gets smaller until it fits.
  function fitTables() {
    const tables = [...document.querySelectorAll("table")].filter((t) => !t.parentElement.closest("table"));
    for (const t of tables) {
      t.style.fontSize = "";
      t.removeAttribute("data-np-tight");
    }
    const room = (t) => {
      const c = getComputedStyle(t.parentElement);
      return t.parentElement.clientWidth - parseFloat(c.paddingLeft) - parseFloat(c.paddingRight);
    };
    // (the widest piece: one that runs over a page break has a piece on each page)
    const width = (t) => Math.max(0, ...[...t.getClientRects()].map((r) => r.width));
    const wide = (list) => list.map((t) => [t, room(t) / width(t), parseFloat(getComputedStyle(t).fontSize)]).filter(([, k]) => k > 0 && k < 0.997);
    const smaller = (list, least) => {
      for (const [t, k, size] of list) t.style.fontSize = `${(size * Math.max(least, k * 0.97)).toFixed(2)}px`;
      return wide(list.map(([t]) => t));
    };
    const left = smaller(wide(tables), 0.7);
    for (const [t] of left) t.setAttribute("data-np-tight", "");
    let rest = wide(left.map(([t]) => t));
    for (let i = 0; i < 4 && rest.length; i++) rest = smaller(rest, 0.6);
  }

  // Which paragraphs the publisher justifies, and which just start at the
  // left: the person's choice replaces only those (verse, titles and other
  // centred lines stay as they are).
  function tagAlignment() {
    let n = 0;
    for (const el of document.body.querySelectorAll("p, li, blockquote, dd, div")) {
      if (++n > 6000) break;
      const a = getComputedStyle(el).textAlign;
      if (a === "justify") el.setAttribute("data-np-align", "j");
      else if ((a === "start" || a === "left") && el.tagName.toUpperCase() !== "DIV") el.setAttribute("data-np-align", "l");
    }
  }

  function place(at, reason) {
    fingerAt = Math.max(fingerAt, performance.now() - 2500);
    if (at.last) goPage(maxPage(), reason);
    else if (at.anchor) goAnchor(at.anchor, reason);
    else if (typeof at.word === "number") goWord(at.word, reason);
    else goPage(0, reason);
    if (at.flash) flash(at.flash[0], at.flash[1]);
  }

  // Pictures and fonts that load after the first layout.
  let refitTimer = 0;
  function refit() {
    clearTimeout(refitTimer);
    refitTimer = setTimeout(() => {
      if (!ready || drag) return;
      const before = pages;
      const keep = anchorWord >= 0 ? anchorWord : firstWordOn(page);
      fitMath();
      fitTables();
      measure();
      if (TOKENS.length && !L.scroll) {
        const p = pageOf(keep);
        if (p !== page || before !== pages) goPage(p, "layout");
      } else if (before !== pages) report("layout");
      paintMarks();
      drawSelection();
      placeRuler();
    }, 60);
  }
  document.addEventListener("load", refit, true);
  document.addEventListener("error", refit, true);

  // ---- painting on words ------------------------------------------------------

  const API = typeof window.Highlight === "function" && window.CSS && CSS.highlights && !CFG.noHighlightApi;
  const PRIORITY = { "np-yellow": 1, "np-green": 1, "np-blue": 1, "np-pink": 1, "np-sentence": 2, "np-selection": 3, "np-word-idle": 4, "np-word": 4, "np-flash": 5 };
  const boxes = document.createElement("div");
  boxes.id = "np-boxes";
  boxes.setAttribute("data-np-ui", "");
  boxes.setAttribute("aria-hidden", "true");

  const lit = new Map();
  // WebKit paints only the letters' own height anew, and the colour is taller
  // on a line with an equation: a bar of it stayed under the word. A range
  // that goes into a highlight, even one nobody sees, is painted anew with
  // every box in it: so whole paragraphs go through this one.
  const again = API ? new Highlight() : null;
  function paintAgain(ranges) {
    for (const r of ranges) {
      const whole = document.createRange();
      whole.setStartBefore(blockOf(r.startContainer));
      whole.setEndAfter(blockOf(r.endContainer));
      again.add(whole);
    }
    again.clear();
  }

  function paint(name, ranges) {
    const list = ranges.filter(Boolean);
    if (API) {
      // One highlight per name, emptied and filled again. WebKit cleans up
      // behind a range that is taken out, but in columns not behind a
      // highlight that is replaced or deleted (seen on iOS 26).
      let h = lit.get(name);
      if (!h) {
        h = new Highlight();
        h.priority = PRIORITY[name] || 0;
        lit.set(name, h);
        CSS.highlights.set(name, h);
      }
      const touched = [...h, ...list];
      h.clear();
      for (const r of list) h.add(r);
      paintAgain(touched);
      return;
    }
    // Older engines: boxes laid over the words.
    for (const old of [...boxes.querySelectorAll(`[data-of="${name}"]`)]) old.remove();
    for (const r of list) {
      for (const b of r.getClientRects()) {
        const d = document.createElement("div");
        d.dataset.of = name;
        d.className = `np-box ${name}`;
        d.style.cssText = `left:${b.left + window.pageXOffset}px;top:${b.top + window.pageYOffset}px;width:${b.width}px;height:${b.height}px`;
        boxes.appendChild(d);
      }
    }
  }

  function markElement(cls, i) {
    for (const el of [...document.querySelectorAll(`.${cls}`)]) el.classList.remove(cls);
    const t = TOKENS[i];
    if (t && t.el) t.el.classList.add(cls);
  }

  let marks = [];
  function paintMarks() {
    for (const c of ["yellow", "green", "blue", "pink"]) paint(`np-${c}`, marks.filter((m) => m.color === c).map((m) => rangeOf(clampWord(m.start), clampWord(m.end))));
    for (const old of [...document.querySelectorAll(".np-note")]) old.remove();
    for (const m of marks) {
      if (!m.note) continue;
      const box = rectOf(clampWord(m.end));
      if (!box) continue;
      const b = document.createElement("div");
      b.className = `np-note np-note-${m.color}`;
      b.setAttribute("data-np-ui", "");
      b.setAttribute("aria-hidden", "true");
      b.style.left = `${box.right + window.pageXOffset - 4}px`;
      b.style.top = `${box.top + window.pageYOffset - 7}px`;
      document.body.appendChild(b);
    }
  }
  const clampWord = (i) => Math.min(TOKENS.length - 1, Math.max(0, i));

  let flashTimer = 0;
  function flash(s, e) {
    paint("np-flash", [rangeOf(clampWord(s), clampWord(e))]);
    markElement("np-flash-el", s);
    clearTimeout(flashTimer);
    flashTimer = setTimeout(() => {
      paint("np-flash", []);
      markElement("np-flash-el", -1);
    }, 2600);
  }

  let voice = null;
  function speak(m) {
    voice = m;
    root.classList.toggle("np-paused", !m.playing);
    const i = clampWord(m.word);
    const word = m.show === "word" || m.show === "both" ? [rangeOf(i, i)] : [];
    // Speaking: the word is filled. Paused: only marked.
    paint("np-word", m.playing ? word : []);
    paint("np-word-idle", m.playing ? [] : word);
    paint("np-sentence", (m.show === "sentence" || m.show === "both") && m.sentence ? [rangeOf(clampWord(m.sentence[0]), clampWord(m.sentence[1]))] : []);
    markElement("np-el-on", m.show === "none" ? -1 : i);
    if (m.follow && TOKENS.length) {
      if (L.scroll) {
        const box = rectOf(i);
        if (box && performance.now() - lastUserScroll > 4000 && (box.top < L.height * 0.12 || box.bottom > L.height * 0.8)) goWord(i, "voice", "turn");
      } else if (!drag && !sel) {
        const p = pageOf(i);
        if (p !== page) goPage(p, "voice", "turn");
      }
    }
    if (ruler.on) rulerToWord(i);
  }
  function hush() {
    voice = null;
    paint("np-word", []);
    paint("np-word-idle", []);
    paint("np-sentence", []);
    markElement("np-el-on", -1);
  }

  // ---- the reading ruler ---------------------------------------------------------

  const ruler = { on: false, line: 0, page: -1, lines: [] };
  const band = document.createElement("div");
  band.id = "np-ruler";
  band.setAttribute("data-np-ui", "");
  band.setAttribute("aria-hidden", "true");

  function linesHere() {
    const out = [];
    const a = L.scroll ? wordAtY(4) : firstWordOn(page);
    const b = L.scroll ? wordAtY(L.height - 4) : firstWordOn(page + 1) - 1;
    for (let i = a; i <= Math.min(b, a + 1500); i++) {
      const box = rectOf(i);
      if (!box) continue;
      const prev = out[out.length - 1];
      const mid = (box.top + box.bottom) / 2;
      if (prev && mid > prev.top && mid < prev.bottom && Math.abs(box.left - prev.left) < L.stride) {
        prev.top = Math.min(prev.top, box.top);
        prev.bottom = Math.max(prev.bottom, box.bottom);
        prev.right = Math.max(prev.right, box.right);
        prev.end = i;
      } else out.push({ top: box.top, bottom: box.bottom, left: box.left, right: box.right, start: i, end: i });
    }
    return out;
  }

  function placeRuler(line) {
    if (!ruler.on || !ready) {
      band.style.display = "none";
      return;
    }
    if (typeof line === "number") ruler.line = line;
    ruler.page = page;
    ruler.lines = linesHere();
    if (!ruler.lines.length) {
      band.style.display = "none";
      return;
    }
    ruler.line = Math.min(ruler.lines.length - 1, Math.max(0, ruler.line));
    const b = ruler.lines[ruler.line];
    const col = L.scroll ? 0 : Math.max(0, Math.round((b.left - L.margin) / (L.columnWidth + L.gap)));
    band.style.display = "block";
    band.style.left = `${L.margin + col * (L.columnWidth + L.gap) - 10}px`;
    band.style.width = `${L.columnWidth + 20}px`;
    band.style.top = `${b.top - 4}px`;
    band.style.height = `${b.bottom - b.top + 8}px`;
  }
  function rulerToWord(i) {
    if (ruler.page !== page || !ruler.lines.length || L.scroll) ruler.lines = linesHere();
    const k = ruler.lines.findIndex((x) => i >= x.start && i <= x.end);
    if (k >= 0) placeRuler(k);
  }
  function moveRuler(by) {
    if (!ruler.on) return;
    const to = ruler.line + by;
    if (to >= ruler.lines.length) {
      if (page < maxPage()) goPage(page + 1, "turn", "turn");
      else send({ type: "edge", dir: 1 });
    } else if (to < 0) {
      if (page > 0) {
        goPage(page - 1, "turn", "turn");
        placeRuler(1e6);
      } else send({ type: "edge", dir: -1 });
    } else placeRuler(to);
  }

  // ---- which word is here -----------------------------------------------------------

  function caretAt(x, y) {
    if (document.caretPositionFromPoint) {
      const p = document.caretPositionFromPoint(x, y);
      return p ? { node: p.offsetNode, offset: p.offset } : null;
    }
    if (document.caretRangeFromPoint) {
      const r = document.caretRangeFromPoint(x, y);
      return r ? { node: r.startContainer, offset: r.startOffset } : null;
    }
    return null;
  }

  /** @param near also when the point is beside the words (dragging a selection) */
  function wordAt(x, y, near) {
    const el = document.elementFromPoint(x, y);
    for (let e = el; e && e !== document.body; e = e.parentElement) if (EL_TOKEN.has(e)) return EL_TOKEN.get(e);
    let hit = -1;
    const c = caretAt(x, y);
    if (c && c.node && c.node.nodeType === 3) {
      let k = NODE_FIRST.get(c.node);
      if (k !== undefined) {
        while (k < TOKENS.length && TOKENS[k].node === c.node) {
          hit = k;
          if (c.offset <= TOKENS[k].end) break;
          k += 1;
        }
      }
    }
    if (hit >= 0) {
      for (const i of [hit, hit - 1, hit + 1]) {
        const r = i >= 0 && i < TOKENS.length ? rangeOf(i, i) : null;
        if (!r) continue;
        for (const b of r.getClientRects()) if (x >= b.left - 5 && x <= b.right + 5 && y >= b.top - 5 && y <= b.bottom + 5) return i;
      }
    }
    if (!near) return -1;
    if (hit >= 0) return hit;
    // Between lines or in the margin: the closest word on the screen.
    let best = -1;
    let score = Infinity;
    const a = L.scroll ? wordAtY(0) : firstWordOn(page);
    const b = L.scroll ? wordAtY(L.height) : firstWordOn(page + 1) - 1;
    for (let i = a; i <= Math.min(b, a + 1500); i++) {
      const box = rectOf(i);
      if (!box) continue;
      const dy = y < box.top ? box.top - y : y > box.bottom ? y - box.bottom : 0;
      const dx = x < box.left ? box.left - x : x > box.right ? x - box.right : 0;
      const d = dy * 4 + dx;
      if (d < score) {
        score = d;
        best = i;
      }
    }
    return best;
  }

  // ---- selection ------------------------------------------------------------------------

  let sel = null; // {a, b, touch}
  const handleA = document.createElement("div");
  const handleB = document.createElement("div");
  for (const [h, name] of [[handleA, "start"], [handleB, "end"]]) {
    h.className = `np-handle np-handle-${name}`;
    h.setAttribute("data-np-ui", "");
    h.setAttribute("aria-hidden", "true");
  }

  function textOf(s, e) {
    let out = "";
    for (let i = s; i <= e; i++) {
      const t = TOKENS[i];
      const w = t.el ? t.el.getAttribute("data-np-text") || t.el.getAttribute("alt") || "" : t.node.nodeValue.slice(t.start, t.end);
      if (!w) continue;
      out += out ? (PIDS[i] !== PIDS[i - 1] ? `\n\n${w}` : ` ${w}`) : w;
    }
    return out;
  }

  function selectionBox(s, e) {
    const r = rangeOf(s, e);
    if (!r) return null;
    let box = null;
    for (const b of r.getClientRects()) {
      if (b.right < 0 || b.left > L.width || b.bottom < 0 || b.top > L.height || !b.width) continue;
      box = box
        ? { left: Math.min(box.left, b.left), top: Math.min(box.top, b.top), right: Math.max(box.right, b.right), bottom: Math.max(box.bottom, b.bottom) }
        : { left: b.left, top: b.top, right: b.right, bottom: b.bottom };
    }
    return box;
  }

  function drawSelection() {
    const touch = sel && sel.touch;
    const s = sel ? Math.min(sel.a, sel.b) : 0;
    const e = sel ? Math.max(sel.a, sel.b) : 0;
    paint("np-selection", touch ? [rangeOf(s, e)] : []);
    for (const [h, i, side] of [[handleA, s, "left"], [handleB, e, "right"]]) {
      const box = touch ? rectOf(i) : null;
      h.style.display = box ? "block" : "none";
      if (!box) continue;
      h.style.left = `${box[side] + window.pageXOffset}px`;
      h.style.top = `${box.top + window.pageYOffset}px`;
      h.style.setProperty("--np-line", `${box.bottom - box.top}px`);
    }
  }

  // Words that stay as they are for a moment count as chosen, also with the
  // finger still down: its bar must come even when the page never hears that the
  // finger went up (iOS keeps that to itself when the page was busy meanwhile).
  let restTimer = 0;

  function tellSelection(done) {
    clearTimeout(restTimer);
    if (!sel) return send({ type: "select", none: true });
    if (!done) restTimer = setTimeout(() => tellSelection(true), 1200);
    const s = Math.min(sel.a, sel.b);
    const e = Math.max(sel.a, sel.b);
    return send({ type: "select", start: s, end: e, text: done ? textOf(s, e) : "", box: selectionBox(s, e), done: !!done });
  }

  function clearSelection(quiet) {
    if (!sel) return;
    sel = null;
    clearTimeout(restTimer);
    const n = window.getSelection();
    if (n && n.rangeCount) n.removeAllRanges();
    drawSelection();
    if (!quiet) send({ type: "select", none: true });
  }

  // A mouse or the keyboard selects the browser's own way; take it over in words.
  let nativeTimer = 0;
  let pointerDown = false;
  function readNativeSelection() {
    const n = window.getSelection();
    if (!n || n.isCollapsed || !n.rangeCount) {
      if (sel && !sel.touch) {
        sel = null;
        send({ type: "select", none: true });
      }
      return;
    }
    const r = n.getRangeAt(0);
    const first = tokenFrom(r.startContainer, r.startOffset, false);
    const last = tokenFrom(r.endContainer, r.endOffset, true);
    if (first < 0 || last < 0 || last < first) return;
    sel = { a: first, b: last, touch: false };
    tellSelection(true);
  }
  function tokenFrom(node, offset, isEnd) {
    if (node.nodeType === 3 && NODE_FIRST.has(node)) {
      let k = NODE_FIRST.get(node);
      let hit = -1;
      for (; k < TOKENS.length && TOKENS[k].node === node; k++) {
        if (isEnd ? TOKENS[k].start < offset : TOKENS[k].end > offset) {
          hit = k;
          if (!isEnd) return hit;
        }
      }
      if (hit >= 0) return hit;
      return isEnd ? NODE_FIRST.get(node) - 1 : k < TOKENS.length ? k : -1;
    }
    const probe = document.createRange();
    probe.setStart(node, offset);
    let lo = 0;
    let hi = TOKENS.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      const t = TOKENS[mid];
      const at = t.el ? probe.comparePoint(t.el.parentNode, [...t.el.parentNode.childNodes].indexOf(t.el)) : probe.comparePoint(t.node, t.start);
      if (at < 0) lo = mid + 1;
      else hi = mid;
    }
    return isEnd ? lo - 1 : lo < TOKENS.length ? lo : -1;
  }
  // A finger selects the page's own way: without this Android lays a selection
  // of its own, with its own handles, over it.
  document.addEventListener("selectstart", (e) => {
    if (touches.size) e.preventDefault();
  });
  document.addEventListener("selectionchange", () => {
    if (sel && sel.touch) return;
    clearTimeout(nativeTimer);
    nativeTimer = setTimeout(() => {
      if (!pointerDown) readNativeSelection();
    }, 220);
  });

  // ---- touch and mouse ----------------------------------------------------------------------

  let drag = null; // a page being pulled
  let press = null; // the pointer that is down
  let pinch = null;
  const touches = new Map();
  let holdTimer = 0;
  let edgeTimer = 0;
  let swallowClick = 0;
  // A finger's click is its echo: it was dealt with when it went up. iOS calls it
  // a mouse's, and when the phone was busy it comes seconds later, as a tap that
  // would take away what the finger has just selected. A real mouse goes down
  // before it clicks; a click without that is an echo while a finger was here
  // (4 s), or brought this chapter with a tap in the one before (1.5 s).
  let fingerAt = -1e9;
  let fingerUp = false;

  const isUi = (t) => t && t.closest && t.closest(".np-handle, .np-note, #np-next, button");

  document.addEventListener(
    "pointerdown",
    (e) => {
      pointerDown = true;
      if (e.pointerType === "mouse") {
        press = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), mouse: true, moved: false };
        return;
      }
      if (e.isPrimary && touches.size) forgetFingers();
      touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (touches.size === 2) {
        cancelPress();
        if (drag) endDrag(false);
        const [p, q] = [...touches.values()];
        pinch = { from: Math.hypot(p.x - q.x, p.y - q.y) || 1, scale: 1 };
        return;
      }
      if (touches.size > 2) return;
      const handle = e.target && e.target.closest ? e.target.closest(".np-handle") : null;
      press = { id: e.pointerId, x: e.clientX, y: e.clientY, t: performance.now(), handle: handle ? (handle === handleA ? "a" : "b") : null, target: e.target, moved: false, selecting: false, vx: 0, lx: e.clientX, lt: performance.now() };
      if (press.handle && sel) {
        // Drag the end that was taken hold of; the other one stays.
        const s = Math.min(sel.a, sel.b);
        const t = Math.max(sel.a, sel.b);
        sel = press.handle === "a" ? { a: t, b: s, touch: true } : { a: s, b: t, touch: true };
        press.selecting = true;
        try {
          document.body.setPointerCapture(e.pointerId);
        } catch (x) {
          /* not supported */
        }
        return;
      }
      clearTimeout(holdTimer);
      holdTimer = setTimeout(() => {
        if (!press || press.moved || press.selecting) return;
        const i = wordAt(press.x, press.y, false);
        if (i < 0) return;
        press.selecting = true;
        sel = { a: i, b: i, touch: true };
        drawSelection();
        send({ type: "haptic", kind: "select" });
        tellSelection(false);
      }, 420);
    },
    { capture: true },
  );

  // The browser calls this finger the first on the screen: the ones before went
  // up without a word. It would count as the second of two, and nothing but the
  // type size would answer to it.
  function forgetFingers() {
    touches.clear();
    cancelPress();
    if (drag) endDrag(false);
    if (pinch) send({ type: "pinch", scale: pinch.scale, done: true });
    pinch = null;
  }

  function cancelPress() {
    clearTimeout(holdTimer);
    clearTimeout(edgeTimer);
    edgeTimer = 0;
    press = null;
  }

  document.addEventListener(
    "pointermove",
    (e) => {
      if (touches.has(e.pointerId)) touches.set(e.pointerId, { x: e.clientX, y: e.clientY });
      if (pinch && touches.size === 2) {
        const [p, q] = [...touches.values()];
        pinch.scale = Math.hypot(p.x - q.x, p.y - q.y) / pinch.from;
        send({ type: "pinch", scale: pinch.scale, done: false });
        return;
      }
      if (!press || press.id !== e.pointerId) return;
      const dx = e.clientX - press.x;
      const dy = e.clientY - press.y;
      if (press.mouse) {
        if (Math.abs(dx) > 6 || Math.abs(dy) > 6) press.moved = true;
        return;
      }
      if (press.selecting) {
        extendTo(e.clientX, e.clientY);
        return;
      }
      if (!press.moved && Math.abs(dx) < 9 && Math.abs(dy) < 9) return;
      clearTimeout(holdTimer);
      const now = performance.now();
      if (now > press.lt) press.vx = 0.7 * ((e.clientX - press.lx) / (now - press.lt)) + 0.3 * press.vx;
      press.lx = e.clientX;
      press.lt = now;
      if (!press.moved) {
        press.moved = true;
        press.across = Math.abs(dx) > Math.abs(dy);
        if (!L.scroll && press.across && !sel) drag = { from: scrollerX(), base: page, pulled: 0 };
      }
      if (drag) pull(dx * sign());
      else if (ruler.on && !press.across && !L.scroll) {
        const steps = Math.trunc((e.clientY - press.y) / 26);
        if (steps !== (press.steps || 0)) {
          placeRuler(ruler.line + steps - (press.steps || 0));
          press.steps = steps;
        }
      }
    },
    { capture: true, passive: true },
  );

  function pull(dx) {
    cancelAnimationFrame(moving);
    moving = 0;
    drag.dx = dx;
    const beyond = (dx > 0 && drag.base === 0) || (dx < 0 && drag.base === maxPage());
    if (beyond) {
      drag.pulled = 1;
      setX(drag.base * L.stride);
      send({ type: "pull", dx, dir: dx > 0 ? -1 : 1 });
      return;
    }
    if (drag.pulled) {
      drag.pulled = 0;
      send({ type: "pull", dx: 0, dir: 0 });
    }
    if (L.turn === "slide") setX(drag.base * L.stride - dx);
  }

  function endDrag(commit) {
    const d = drag;
    drag = null;
    if (!d) return;
    const dir = (d.dx || 0) > 0 ? -1 : 1;
    if (d.pulled) {
      send({ type: "pullEnd", dir, commit });
      return;
    }
    if (commit && d.base + dir >= 0 && d.base + dir <= maxPage()) goPage(d.base + dir, "turn", "turn");
    else if (L.turn === "slide") glide(scrollerX(), d.base * L.stride, 160);
  }

  function extendTo(x, y) {
    const i = wordAt(x, y, true);
    if (i >= 0 && sel && i !== sel.b) {
      sel.b = i;
      drawSelection();
      tellSelection(false);
    }
    // Held at the edge: go on to the next screen.
    const dir = x > L.width - 22 ? 1 : x < 22 ? -1 : 0;
    if (!dir || L.scroll) {
      clearTimeout(edgeTimer);
      edgeTimer = 0;
    } else if (!edgeTimer) {
      edgeTimer = setTimeout(() => {
        edgeTimer = 0;
        if (!sel || !press) return;
        const to = page + dir * sign();
        if (to < 0 || to > maxPage()) return;
        goPage(to, "turn", "turn");
        sel.b = clampWord(dir * sign() > 0 ? firstWordOn(to) : firstWordOn(to + 1) - 1);
        setTimeout(drawSelection, 280);
        tellSelection(false);
      }, 650);
    }
  }

  function up(e) {
    pointerDown = false;
    const wasPinch = pinch;
    touches.delete(e.pointerId);
    if (wasPinch) {
      if (touches.size < 2) {
        pinch = null;
        send({ type: "pinch", scale: wasPinch.scale, done: true });
        swallowClick = performance.now() + 400;
        fingerAt = performance.now();
      }
      return;
    }
    const p = press;
    if (!p || p.id !== e.pointerId) return;
    if (p.mouse) {
      press = p; // the click event decides
      if (p.moved) setTimeout(readNativeSelection, 0);
      return;
    }
    cancelPress();
    swallowClick = performance.now() + 500;
    fingerAt = performance.now();
    fingerUp = e.type === "pointerup";
    if (p.selecting) {
      drawSelection();
      tellSelection(true);
      return;
    }
    if (drag) {
      const dx = drag.dx || 0;
      const v = p.vx * sign();
      const quick = Math.abs(v) > 0.35 && Math.sign(v) === Math.sign(dx) && performance.now() - p.lt < 120;
      endDrag(e.type === "pointerup" && (quick || Math.abs(dx) > L.width * 0.22));
      return;
    }
    if (p.moved || e.type !== "pointerup") return;
    tap(e.clientX, e.clientY, p.target, false);
  }
  document.addEventListener("pointerup", up, { capture: true });
  document.addEventListener("pointercancel", up, { capture: true });
  // A finger is dealt with when it goes up: no click after it. Waiting for that
  // click isn't enough, on a busy page it comes late, iOS calls it a mouse's,
  // and it can land in the chapter the tap turned to. A screen reader's press
  // has no finger and keeps its click; a book's own player gets its taps.
  document.addEventListener(
    "touchend",
    (e) => {
      if (fingerUp && e.cancelable && !e.target.closest?.("audio, video, input, select, textarea, button, summary")) e.preventDefault();
      fingerUp = false;
    },
    { capture: true, passive: false },
  );

  function markAt(x, y) {
    const i = wordAt(x, y, false);
    return i < 0 ? null : marks.find((m) => i >= m.start && i <= m.end) || null;
  }

  /** Links in the text, on a picture's map, and inside drawings (xlink:href). */
  const linkOf = (t) => (t && t.closest ? t.closest("a[*|href], area[href]") : null);

  function follow(a) {
    const href = a.getAttribute("href") || a.getAttribute("xlink:href") || "";
    if (!href) return;
    if (href.charAt(0) === "#") {
      let id = href.slice(1);
      try {
        id = decodeURIComponent(id);
      } catch (x) {
        /* as written */
      }
      const from = L.scroll ? wordAtY(4) : firstWordOn(page);
      send({ type: "jump", first: from });
      goAnchor(id, "link");
      return;
    }
    const url = a.href && a.href.baseVal !== undefined ? a.href.baseVal : a.href;
    send({ type: "link", href: String(url), external: /^(https?:|mailto:|tel:)/i.test(href) && a.host !== location.host });
  }

  function tap(x, y, target, mouse) {
    if (sel && sel.touch) {
      clearSelection();
      return;
    }
    const link = linkOf(target);
    if (link) {
      follow(link);
      return;
    }
    const mark = markAt(x, y);
    if (mark) {
      const box = selectionBox(clampWord(mark.start), clampWord(mark.end));
      send({ type: "mark", id: mark.id, box });
      return;
    }
    if (!L.scroll && !mouse) {
      if (x > L.width - 56 && y < L.top + 44) return send({ type: "corner" });
      const zone = L.width * 0.22;
      if (x < zone) return turn(-1 * sign());
      if (x > L.width - zone) return turn(1 * sign());
    }
    const i = wordAt(x, y, false);
    return send({ type: "tap", word: i, x, y, mouse: !!mouse });
  }

  document.addEventListener(
    "click",
    (e) => {
      const p = press;
      press = null;
      const link = linkOf(e.target);
      if (link) e.preventDefault();
      // A touch was dealt with when the finger went up. Its click can land in another
      // chapter than the finger did, when that tap turned to it.
      if (performance.now() < swallowClick || /touch|pen/.test(e.pointerType)) return;
      if (!(p && p.mouse) && performance.now() - fingerAt < 4000) return;
      if (isUi(e.target)) return;
      if (e.button !== 0 || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return;
      // A keyboard or a screen reader presses links with a click of its own.
      if (e.detail === 0) {
        if (link) follow(link);
        return;
      }
      if (e.detail > 1 || (p && p.moved)) return;
      const n = window.getSelection();
      if (n && !n.isCollapsed) return;
      tap(e.clientX, e.clientY, e.target, true);
    },
    true,
  );
  // The middle button opens links in a new tab by itself: here the app is asked, as always.
  document.addEventListener(
    "auxclick",
    (e) => {
      const link = linkOf(e.target);
      if (!link) return;
      e.preventDefault();
      if (e.button === 1) follow(link);
    },
    true,
  );
  document.addEventListener("contextmenu", (e) => {
    if (touches.size || (sel && sel.touch) || performance.now() < swallowClick) e.preventDefault();
  });

  let wheelAt = 0;
  let wheelSum = 0;
  window.addEventListener(
    "wheel",
    (e) => {
      if (L.scroll) {
        lastUserScroll = performance.now();
        return;
      }
      if (e.ctrlKey) return;
      e.preventDefault();
      const now = performance.now();
      const d = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX * sign() : e.deltaY;
      // One turn per gesture: what a trackpad sends after it is momentum.
      if (now - wheelAt < 260) {
        wheelAt = now;
        return;
      }
      wheelSum += e.deltaMode === 1 ? d * 30 : d;
      if (Math.abs(wheelSum) < 40) return;
      turn(wheelSum > 0 ? 1 : -1);
      wheelSum = 0;
      wheelAt = now;
    },
    { passive: false },
  );
  window.addEventListener("touchmove", () => (lastUserScroll = performance.now()), { passive: true });

  document.addEventListener("keydown", (e) => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const t = e.target;
    if (t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName))) return;
    if (e.key === "Enter" && t && (linkOf(t) || (t.closest && t.closest("button")))) return;
    if (/^(ArrowLeft|ArrowRight| |PageUp|PageDown|Home|End)$/.test(e.key) || (/^Arrow(Up|Down)$/.test(e.key) && (!L.scroll || e.shiftKey))) e.preventDefault();
    send({ type: "key", key: e.key, shift: e.shiftKey });
  });

  // ---- finding a passage (Ask's sources) -------------------------------------------------------

  const plain = (s) => String(s).toLowerCase().replace(/[^a-z0-9]+/g, "");
  function find(text, ref) {
    const needle = plain(text);
    let index = -1;
    if (needle.length >= 12) {
      let hay = "";
      const starts = [];
      for (const t of TOKENS) {
        starts.push(hay.length);
        if (!t.el) hay += plain(t.node.nodeValue.slice(t.start, t.end));
      }
      for (const probe of [needle, needle.slice(0, 64), needle.slice(0, 32)]) {
        if (index >= 0 || probe.length < 12) continue;
        const at = hay.indexOf(probe);
        if (at < 0) continue;
        let lo = 0;
        let hi = starts.length - 1;
        while (lo < hi) {
          const mid = (lo + hi + 1) >> 1;
          if (starts[mid] <= at) lo = mid;
          else hi = mid - 1;
        }
        index = lo;
      }
    }
    send({ type: "found", ref, index });
  }

  // ---- text documents: built from plain data, never from markup -----------------------------------

  function build(blocks, heading) {
    const frag = document.createDocumentFragment();
    if (heading) {
      const h = document.createElement("h1");
      h.className = "np-title";
      h.setAttribute("data-np-ui", "");
      h.textContent = heading;
      frag.appendChild(h);
    }
    for (const b of blocks) {
      const el = document.createElement(b.kind === "heading" ? "h2" : b.kind === "math" ? "div" : "p");
      if (b.kind === "math") {
        el.className = "np-display";
        el.appendChild(atom(b));
      } else {
        const parts = b.parts || [b.text];
        for (const part of parts) el.appendChild(typeof part === "string" ? document.createTextNode(part) : atom(part));
      }
      frag.appendChild(el);
    }
    document.body.appendChild(frag);
  }
  function atom(m) {
    const s = document.createElement("span");
    s.setAttribute("data-np-atom", "");
    s.setAttribute("data-np-text", m.show || "");
    s.className = m.display ? "np-math np-display" : "np-math";
    // m.html is KaTeX's own output, made in the host page from the TeX.
    if (m.html) s.innerHTML = m.html;
    else {
      s.setAttribute("role", "math");
      s.textContent = m.show || "";
    }
    return s;
  }

  // ---- messages from the host ---------------------------------------------------------------------

  const COMMANDS = {
    apply,
    place: (m) => place(m.at || {}, m.reason || "go"),
    turn: (m) => turn(m.dir > 0 ? 1 : -1),
    line: (m) => moveRuler(m.by | 0),
    speak,
    hush,
    marks: (m) => {
      marks = Array.isArray(m.items) ? m.items : [];
      if (ready) paintMarks();
    },
    ruler: (m) => {
      ruler.on = !!m.on;
      placeRuler(0);
      if (ruler.on && voice) rulerToWord(clampWord(voice.word));
    },
    clear: () => clearSelection(true),
    find: (m) => find(m.text, m.ref),
    focus: () => window.focus(),
    report: () => report("asked"),
    // The page card in skim mode: the host passes the finger on.
    drag: (m) => {
      if (L.scroll) return;
      if (!drag) drag = { from: scrollerX(), base: page, pulled: 0 };
      pull(m.dx * sign());
      if (m.end) endDrag(!!m.commit);
    },
  };
  window.addEventListener("message", (e) => {
    if (e.source !== window.parent || (PARENT !== "*" && e.origin !== PARENT)) return;
    const m = e.data && e.data.__nph;
    if (m && typeof m.type === "string" && Object.prototype.hasOwnProperty.call(COMMANDS, m.type)) COMMANDS[m.type](m);
  });

  /** The book's own style sheets, or two seconds, whichever comes first. */
  function stylesheets() {
    const waiting = [...document.querySelectorAll("link[rel~=stylesheet]")].filter((l) => !l.sheet);
    if (!waiting.length) return Promise.resolve();
    const all = waiting.map((l) => new Promise((ok) => ["load", "error"].forEach((t) => l.addEventListener(t, ok, { once: true }))));
    return Promise.race([Promise.all(all), new Promise((ok) => setTimeout(ok, 2000))]);
  }

  // Firefox on a busy machine: right after parsing nothing has a box yet, so every
  // word would look hidden (and be skipped by the voice), and all fit on one page.
  function laidOut() {
    return new Promise((done) => {
      const look = (n) => {
        if (document.body.getClientRects().length || n > 200) done();
        else setTimeout(look, 10, n + 1);
      };
      look(0);
    });
  }

  function start() {
    if (TEXT) build(CFG.blocks || [], CFG.heading || "");
    document.body.setAttribute("tabindex", "-1");
    holdText();
    tokenize();
    for (const el of [end, pad, boxes, band, handleA, handleB]) document.body.appendChild(el);
    if (TEXT) laidOut().then(() => send({ type: "loaded" }));
    else {
      stylesheets()
        .then(laidOut)
        .then(() => {
          tagAlignment();
          quiet();
          send({ type: "loaded" });
        });
    }
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start);
  else start();
})();
