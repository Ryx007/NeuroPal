// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// A text document (PDF, arXiv, Word, Markdown, plain text) as the reader sees
// it: one stream of words that the page, the highlight, the voice, the saved
// place, bookmarks and Ask's citations all share.
//
// Made from GET /documents/:id/text. THE RULE every client must keep: the
// words are those of all paragraphs, in order, and nothing else changes them.
//   paragraph   the text between blank lines, white space made single spaces
//   word        what stands between spaces
//   equation    one word: $…$ or $$…$$ inside a sentence, or a paragraph that
//               is nothing but an equation ($$…$$, \[…\], or the broken
//               symbols a PDF makes of one)
// Chapters, parts and long paragraphs only say where things are shown.
//
// Pure, no regular expression with a look-behind (older Safari), written so
// that Dart and Swift can follow it line by line: fixtures/text-cases.json.

// ---- equations ------------------------------------------------------------------

/**
 * The next equation at or after `from`, the way Pandoc finds them: no space
 * just inside the dollars and no digit right after the closing one, so
 * "$12 now or $8 later" is money. An escaped \$ is a dollar.
 * @returns {{start:number,end:number,tex:string,display:boolean}|null}
 */
export function nextEquation(s, from = 0) {
  let i = s.indexOf("$", from);
  while (i !== -1) {
    if (i > 0 && s[i - 1] === "\\") {
      i = s.indexOf("$", i + 1);
      continue;
    }
    if (s[i + 1] === "$") {
      const close = s.indexOf("$$", i + 2);
      if (close === -1) return null;
      const tex = s.slice(i + 2, close).trim();
      if (tex) return { start: i, end: close + 2, tex, display: true };
      i = s.indexOf("$", close + 2);
      continue;
    }
    let close = s.indexOf("$", i + 1);
    while (close !== -1 && s[close - 1] === "\\") close = s.indexOf("$", close + 1);
    if (close === -1) return null;
    const digit = s[close + 1] >= "0" && s[close + 1] <= "9";
    if (close > i + 1 && s[i + 1] !== " " && s[close - 1] !== " " && !digit) {
      return { start: i, end: close + 1, tex: s.slice(i + 1, close).trim(), display: false };
    }
    i = close;
  }
  return null;
}

/** The LaTeX of a paragraph that is one equation and nothing else, or null. */
export function equationParagraph(p) {
  if (p.startsWith("\\[") && p.endsWith("\\]") && p.length > 4 && p.indexOf("\\]") === p.length - 2) return p.slice(2, -2).trim() || null;
  if (p[0] !== "$") return null;
  const m = nextEquation(p, 0);
  return m && m.start === 0 && m.end === p.length ? m.tex : null;
}

const STRONG_MATH = "〈〉⟨⟩∆∂ˆ†∑∏∫√ℏ";
const MATH = `${STRONG_MATH}±×÷≈≠≡≤≥ωθφχψΨΦΩαβγδεσρλμνπ∞′″|`;
const OPERATORS = "=+−^_/-";

/** What the text layer of a PDF makes of a typeset equation: mostly symbols and one-letter words. */
export function isSymbolParagraph(p) {
  if (p.length < 8 || p.length > 500) return false;
  let strong = false;
  let symbols = 0;
  for (const c of p) {
    if (MATH.includes(c)) symbols += 1;
    if (OPERATORS.includes(c)) symbols += 1;
    if (STRONG_MATH.includes(c)) strong = true;
  }
  if (!strong || symbols < 6) return false;
  const words = p.split(" ");
  let short = 0;
  for (const w of words) {
    let letters = 0;
    for (let i = 0; i < w.length; i++) {
      const c = w.charCodeAt(i) | 32;
      if (c >= 97 && c <= 122) letters += 1;
    }
    if (letters <= 2) short += 1;
  }
  return short / words.length > 0.55;
}

const GREEK = {
  alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ε", varepsilon: "ε", zeta: "ζ", eta: "η", theta: "θ", vartheta: "ϑ", iota: "ι", kappa: "κ",
  lambda: "λ", mu: "μ", nu: "ν", xi: "ξ", pi: "π", rho: "ρ", sigma: "σ", tau: "τ", upsilon: "υ", phi: "φ", varphi: "φ", chi: "χ", psi: "ψ", omega: "ω",
  Gamma: "Γ", Delta: "Δ", Theta: "Θ", Lambda: "Λ", Xi: "Ξ", Pi: "Π", Sigma: "Σ", Phi: "Φ", Psi: "Ψ", Omega: "Ω",
};
const SYMBOL = {
  hbar: "ℏ", infty: "∞", partial: "∂", nabla: "∇", pm: "±", mp: "∓", times: "×", cdot: "·", approx: "≈", simeq: "≃", sim: "∼", propto: "∝", equiv: "≡",
  neq: "≠", leq: "≤", geq: "≥", ll: "≪", gg: "≫", int: "∫", oint: "∮", sum: "∑", prod: "∏", otimes: "⊗", oplus: "⊕", dagger: "†", dag: "†", ast: "∗",
  star: "⋆", perp: "⊥", rightarrow: "→", to: "→", Rightarrow: "⇒", leftrightarrow: "↔", langle: "⟨", rangle: "⟩", ell: "ℓ", prime: "′", degree: "°",
  circ: "∘", bullet: "•", ldots: "…", cdots: "⋯", dots: "…", quad: " ", qquad: " ",
};
const RAISED = { 0: "⁰", 1: "¹", 2: "²", 3: "³", 4: "⁴", 5: "⁵", 6: "⁶", 7: "⁷", 8: "⁸", 9: "⁹", "+": "⁺", "-": "⁻", n: "ⁿ", i: "ⁱ" };
const LOWERED = {
  0: "₀", 1: "₁", 2: "₂", 3: "₃", 4: "₄", 5: "₅", 6: "₆", 7: "₇", 8: "₈", 9: "₉", "+": "₊", "-": "₋", a: "ₐ", e: "ₑ", i: "ᵢ", j: "ⱼ", k: "ₖ", m: "ₘ",
  n: "ₙ", o: "ₒ", p: "ₚ", r: "ᵣ", s: "ₛ", t: "ₜ", u: "ᵤ", x: "ₓ",
};
const own = (o, k) => (Object.prototype.hasOwnProperty.call(o, k) ? o[k] : undefined);
function mapAll(text, table) {
  let out = "";
  for (const c of text) {
    const m = own(table, c);
    if (m === undefined) return null;
    out += m;
  }
  return out || null;
}

const group = (x) => {
  const t = x.trim();
  return /[\s+=/−-]/.test(t) ? `(${t})` : t;
};

/** An equation in plain characters: readable, not typeset (search, quotes, a page without KaTeX). */
export function equationText(tex) {
  let s = String(tex || "")
    .trim()
    .slice(0, 4000)
    .replace(/\\(?:left|right)(?![a-zA-Z])/g, "")
    .replace(/\\[,;!:]/g, " ");
  // From the innermost braces outwards.
  for (let i = 0; i < 6; i++) {
    const before = s;
    s = s
      .replace(/\\(?:hat|widehat)\{([^{}])\}/g, "$1\u0302")
      .replace(/\\(?:tilde|widetilde)\{([^{}])\}/g, "$1\u0303")
      .replace(/\\bar\{([^{}])\}/g, "$1\u0304")
      .replace(/\\dot\{([^{}])\}/g, "$1\u0307")
      .replace(/\\(?:mathrm|mathbf|mathcal|mathbb|mathit|text|boldsymbol|operatorname|vec|hat|bar|tilde|widehat|widetilde|overline)\{([^{}]*)\}/g, "$1")
      .replace(/\\[dt]?frac\{([^{}]*)\}\{([^{}]*)\}/g, (_, x, y) => `${group(x)}/${group(y)}`)
      .replace(/\\sqrt\{([^{}]*)\}/g, "√($1)")
      .replace(/\\braket\{([^{}|]*)\|([^{}]*)\}/g, "⟨$1|$2⟩")
      .replace(/\\ket\{([^{}]*)\}/g, "|$1⟩")
      .replace(/\\bra\{([^{}]*)\}/g, "⟨$1|")
      .replace(/\^\{?\\(?:dagger|dag)(?![a-zA-Z])\}?/g, "†")
      .replace(/\^\{([^{}]*)\}/g, (_, g) => mapAll(g, RAISED) || `^(${g})`)
      .replace(/_\{([^{}]*)\}/g, (_, g) => mapAll(g, LOWERED) || `_(${g})`);
    if (s === before) break;
  }
  return (
    s
      .replace(/\\(?:hat|widehat)\s+([A-Za-z])/g, "$1\u0302")
      .replace(/\\tilde\s+([A-Za-z])/g, "$1\u0303")
      .replace(/\\bar\s+([A-Za-z])/g, "$1\u0304")
      .replace(/\\vec\s+([A-Za-z])/g, "$1")
      .replace(/\\sqrt(?![a-zA-Z])/g, "√")
      .replace(/\^([^\s(\\])/g, (_, c) => own(RAISED, c) || `^${c}`)
      .replace(/_([^\s(\\])/g, (_, c) => own(LOWERED, c) || `_${c}`)
      .replace(/\\([a-zA-Z]+)/g, (_, name) => own(GREEK, name) ?? own(SYMBOL, name) ?? name)
      .replace(/[{}]/g, "")
      .replace(/\s+/g, " ")
      .trim() || "▢"
  );
}

// ---- words ------------------------------------------------------------------------

/** A paragraph's words: [{ s, e, tex }], s and e are places in the string, tex is null for a plain word. */
export function paragraphTokens(p) {
  const out = [];
  const plain = (from, to) => {
    let s = from;
    while (s < to) {
      while (s < to && p[s] === " ") s += 1;
      let e = s;
      while (e < to && p[e] !== " ") e += 1;
      if (e > s) out.push({ s, e, tex: null });
      s = e;
    }
  };
  let at = 0;
  for (let m = nextEquation(p, 0); m; m = nextEquation(p, m.end)) {
    plain(at, m.start);
    out.push({ s: m.start, e: m.end, tex: m.tex });
    at = m.end;
  }
  plain(at, p.length);
  return out;
}

/** The paragraphs of a document's text, as the server's contents and page anchors number them. */
export function paragraphsOf(text) {
  return String(text || "")
    .split(/\n{2,}/)
    .map((p) => p.replace(/\s+/g, " ").trim())
    .filter(Boolean);
}

/** How many words a paragraph has. */
export function paragraphWords(p) {
  return equationParagraph(p) !== null || isSymbolParagraph(p) ? 1 : paragraphTokens(p).length;
}

// ---- sentences ----------------------------------------------------------------------

const ABBREVIATIONS = new Set(
  ("e.g. i.e. etc. fig. figs. eq. eqs. ref. refs. al. dr. mr. mrs. ms. prof. vs. cf. approx. no. nos. vol. pp. p. sec. secs. ch. st. jr. sr. dept. univ. ed. eds. " +
    "resp. viz. ca. tab. thm. lem. def. prop. dott. sig. pag. ecc. bzw. z.b. usw. nr.").split(" "),
);
const CLOSERS = "\"”’)]»";
const OPENERS = "\"“‘([«";

export function endsSentence(word, next) {
  let e = word.length;
  while (e > 0 && CLOSERS.includes(word[e - 1])) e -= 1;
  const last = word[e - 1];
  if (last === "!" || last === "?" || last === "…") return true;
  if (last !== ".") return false;
  let s = 0;
  while (s < e && OPENERS.includes(word[s])) s += 1;
  const bare = word.slice(s, e).toLowerCase();
  if (ABBREVIATIONS.has(bare)) return false;
  if (bare.length === 2 && bare[0] >= "a" && bare[0] <= "z") return false; // an initial
  if (next && next[0] >= "a" && next[0] <= "z") return false; // "approx. three"
  return true;
}

/**
 * Which words end a sentence (1) in any stream of words: this file's, or the
 * one an EPUB's page sends. The end of a paragraph always does.
 * @param paraOf the paragraph of every word
 * @param atom   (i) => true for an equation or a picture
 */
export function sentenceEnds(words, paraOf, atom = () => false) {
  const out = new Uint8Array(words.length);
  for (let i = 0; i < words.length; i++) {
    if (i === words.length - 1 || paraOf[i + 1] !== paraOf[i]) out[i] = 1;
    else if (!atom(i) && endsSentence(words[i], atom(i + 1) ? "" : words[i + 1])) out[i] = 1;
  }
  return out;
}

export function sentenceStart(ends, i) {
  let s = Math.min(Math.max(0, i), Math.max(0, ends.length - 1));
  while (s > 0 && !ends[s - 1]) s -= 1;
  return s;
}
/** [first, last] word of the sentence, both included. */
export function sentenceAt(ends, i) {
  let e = Math.min(Math.max(0, i), Math.max(0, ends.length - 1));
  while (e < ends.length - 1 && !ends[e]) e += 1;
  return [sentenceStart(ends, i), e];
}
/** Like the back button of a player: to the start of this sentence, or of the one before when already there. */
export function sentenceBefore(ends, i) {
  const s = sentenceStart(ends, i);
  return i - s >= 2 || s === 0 ? s : sentenceStart(ends, s - 1);
}
export function sentenceAfter(ends, i) {
  return Math.min(Math.max(0, ends.length - 1), sentenceAt(ends, i)[1] + 1);
}
export function paragraphBefore(paraOf, i) {
  const first = (k) => {
    let s = k;
    while (s > 0 && paraOf[s - 1] === paraOf[k]) s -= 1;
    return s;
  };
  if (!paraOf.length) return 0;
  const at = Math.min(Math.max(0, i), paraOf.length - 1);
  const s = first(at);
  return at - s >= 2 || s === 0 ? s : first(s - 1);
}
export function paragraphAfter(paraOf, i) {
  if (!paraOf.length) return 0;
  let e = Math.min(Math.max(0, i), paraOf.length - 1);
  const p = paraOf[e];
  while (e < paraOf.length - 1 && paraOf[e] === p) e += 1;
  return e;
}

// ---- chapters --------------------------------------------------------------------------

const upperStart = (p) => p[0] >= "A" && p[0] <= "Z";
const HEADING_WORD = /^(?:chapter|part|appendix|preface|introduction|bibliography|references|conclusions?|abstract|epilogue|prologue|capitolo|parte|appendice|prefazione|introduzione|bibliografia|conclusioni)(?![a-z])/i;

/** Does this line look like a heading? (documents that came without contents) */
export function looksLikeHeading(p) {
  if (p.length > 70 || ".!?,;".includes(p[p.length - 1])) return false;
  return HEADING_WORD.test(p) || /^\d{1,2}\.? +[A-Z]/.test(p) || (upperStart(p) && p === p.toUpperCase() && /[A-Z]{3}/.test(p));
}

const squash = (s) => String(s).toLowerCase().replace(/[^a-z0-9]+/g, "");
/** Is this paragraph the chapter's own heading line? */
export function isTitleLine(p, title) {
  const a = squash(p);
  const b = squash(title);
  return b.length >= 3 && (a === b || (a.startsWith(b) && a.length <= b.length + 24));
}

const MIN_CHAPTER_PARAGRAPHS = 5;

// Paragraph index where each chapter starts, from the server's contents.
function chaptersFromContents(count, toc, pageMap, pageCount) {
  const known = toc.map((entry, i) => {
    let at = typeof entry.startParagraph === "number" && entry.startParagraph >= 0 ? entry.startParagraph : null;
    if (at === null && entry.startPage) {
      for (const e of pageMap) {
        if (e.page > entry.startPage) break;
        at = e.startParagraph;
      }
    }
    return {
      title: String(entry.title || "").replace(/\s+/g, " ").trim() || `Chapter ${i + 1}`,
      at: at === null ? null : Math.min(at, count - 1),
      // No text anchor and no page map: in proportion, between its neighbours.
      guess: at === null && entry.startPage && pageCount > 0 ? Math.min(count - 1, Math.floor(((entry.startPage - 1) / pageCount) * count + 0.5)) : null,
    };
  });
  const out = [];
  known.forEach((k, i) => {
    let at = k.at;
    if (at === null) {
      if (k.guess === null) return;
      let lo = -1;
      for (let j = i - 1; j >= 0 && lo < 0; j--) if (known[j].at !== null) lo = known[j].at;
      let hi = count;
      for (let j = i + 1; j < known.length && hi === count; j++) if (known[j].at !== null) hi = known[j].at;
      at = Math.max(lo + 1, Math.min(k.guess, hi - 1));
    }
    if (at >= count || (out.length && at <= out[out.length - 1].at)) return;
    out.push({ title: k.title, at });
  });
  return out.length >= 2 ? out : null;
}

// … or from lines that look like headings, when they make a believable book.
function chaptersFromHeadings(paragraphs) {
  const found = [];
  paragraphs.forEach((p, i) => {
    if (looksLikeHeading(p)) found.push({ title: p, at: i });
  });
  // Slivers (a contents page, running heads) belong to the chapter before.
  const out = [];
  found.forEach((h, k) => {
    const end = k + 1 < found.length ? found[k + 1].at : paragraphs.length;
    if (end - h.at - 1 >= MIN_CHAPTER_PARAGRAPHS) out.push(h);
  });
  return out.length >= 3 && out.length <= Math.max(6, paragraphs.length / 15) ? out : null;
}

// ---- the whole document ---------------------------------------------------------------------

/** One chapter frame of the reading page holds at most about this many words (a layout of 0.2 s). */
export const PART_MAX_WORDS = 12000;
/** A chapter starts on a new page unless the one before is shorter than this. */
export const PART_MIN_WORDS = 1500;
/** A wall of text is broken at the next end of a sentence after this many words. */
export const LONG_PARAGRAPH = 160;

/**
 * @param {{text:string, title?:string, toc?:object[], pageMap?:object[], pageCount?:number}} data
 * @param {{maxWords?:number, minWords?:number, longParagraph?:number}} [limits] for tests
 * @returns {{
 *   words: string[], speech: string[], equations: {word:number,tex:string|null}[],
 *   paragraphs: {start:number,end:number,canonical:number,kind:"text"|"heading"|"math",text:string}[],
 *   paraOf: Int32Array, ends: Uint8Array,
 *   chapters: {title:string,start:number,end:number}[], parts: {start:number,end:number,first:number,last:number}[],
 *   anchors: {page:number,position:number}[], pageCount: number }}
 *   every end is one past the last. chapters is empty when the document has none.
 */
export function shapeText(data, limits = {}) {
  const maxWords = limits.maxWords || PART_MAX_WORDS;
  const minWords = limits.minWords ?? PART_MIN_WORDS;
  const long = limits.longParagraph || LONG_PARAGRAPH;
  const canonical = paragraphsOf(data.text);
  const pageMap = (Array.isArray(data.pageMap) ? data.pageMap : [])
    .filter((e) => e && Number.isFinite(e.page) && Number.isFinite(e.startParagraph))
    .sort((a, b) => a.startParagraph - b.startParagraph || a.page - b.page);
  const pageCount = Number.isFinite(data.pageCount) ? Math.max(0, Math.floor(data.pageCount)) : 0;

  let found = null;
  if (canonical.length && Array.isArray(data.toc) && data.toc.length >= 2) {
    found = chaptersFromContents(canonical.length, data.toc, [...pageMap].sort((a, b) => a.page - b.page || a.startParagraph - b.startParagraph), pageCount);
  }
  if (!found) found = chaptersFromHeadings(canonical);
  const titleAt = new Map((found || []).map((c) => [c.at, c.title]));

  const words = [];
  const speech = [];
  const equations = [];
  const paragraphs = [];
  const paraOf = [];
  const startOf = []; // canonical paragraph → its first word
  canonical.forEach((p, c) => {
    const start = words.length;
    startOf.push(start);
    const tex = equationParagraph(p);
    if (tex !== null || isSymbolParagraph(p)) {
      words.push(tex !== null ? equationText(tex) : p);
      speech.push("equation");
      equations.push({ word: start, tex });
      paraOf.push(paragraphs.length);
      paragraphs.push({ start, end: start + 1, canonical: c, kind: "math", text: p });
      return;
    }
    const tokens = paragraphTokens(p);
    const heading = titleAt.has(c) && isTitleLine(p, titleAt.get(c));
    let from = 0; // first token of the piece being made
    tokens.forEach((t, i) => {
      if (t.tex !== null) {
        equations.push({ word: words.length, tex: t.tex });
        words.push(equationText(t.tex));
        speech.push("equation");
      } else {
        const w = p.slice(t.s, t.e);
        words.push(w);
        speech.push(w);
      }
      paraOf.push(paragraphs.length);
      const next = tokens[i + 1];
      const wall = i + 1 - from >= long && tokens.length - i - 1 >= long / 2;
      const cut = wall && t.tex === null && next.s > t.e && endsSentence(p.slice(t.s, t.e), next.tex !== null ? "" : p.slice(next.s, next.e));
      if (!next || cut) {
        paragraphs.push({ start: start + from, end: start + i + 1, canonical: c, kind: heading ? "heading" : "text", text: p.slice(tokens[from].s, t.e) });
        from = i + 1;
      }
    });
  });
  const total = words.length;

  const chapters = [];
  if (found) {
    if (startOf[found[0].at] > 0) chapters.push({ title: "Beginning", start: 0, end: 0 });
    for (const c of found) chapters.push({ title: c.title, start: startOf[c.at], end: 0 });
    chapters.forEach((c, i) => {
      c.end = i + 1 < chapters.length ? chapters[i + 1].start : total;
    });
  }

  const isAtom = new Uint8Array(total);
  for (const e of equations) isAtom[e.word] = 1;

  return {
    words,
    speech,
    equations,
    paragraphs,
    paraOf: Int32Array.from(paraOf),
    ends: sentenceEnds(words, paraOf, (i) => isAtom[i] === 1),
    chapters,
    parts: cutParts(paragraphs, chapters, total, maxWords, minWords),
    anchors: pageMap.filter((e) => e.startParagraph >= 0 && e.startParagraph < canonical.length).map((e) => ({ page: e.page, position: startOf[e.startParagraph] })),
    pageCount,
  };
}

// The pieces the reading page lays out one at a time. Each starts on a new
// page, so there are as few as possible: a paper is one piece; a book has one
// per chapter; a very long chapter is cut into even pieces between paragraphs.
function cutParts(paragraphs, chapters, total, maxWords, minWords) {
  if (!paragraphs.length) return [{ start: 0, end: 0, first: 0, last: 0 }];
  const starts = [0];
  if (total > maxWords) {
    for (const c of chapters) if (c.start - starts[starts.length - 1] >= minWords && total - c.start >= minWords) starts.push(c.start);
  }
  const cuts = [];
  starts.forEach((s, i) => {
    const end = i + 1 < starts.length ? starts[i + 1] : total;
    const pieces = Math.ceil((end - s) / maxWords);
    cuts.push(s);
    for (let k = 1; k < pieces; k++) {
      const goal = s + Math.floor(((end - s) * k) / pieces);
      let lo = 0;
      let hi = paragraphs.length - 1;
      while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (paragraphs[mid].start >= goal) hi = mid;
        else lo = mid + 1;
      }
      const at = paragraphs[lo].start;
      if (at >= goal && at > cuts[cuts.length - 1] && at < end) cuts.push(at);
    }
  });
  const parts = [];
  let p = 0;
  cuts.forEach((start, i) => {
    const end = i + 1 < cuts.length ? cuts[i + 1] : total;
    const first = p;
    while (p < paragraphs.length && paragraphs[p].start < end) p += 1;
    parts.push({ start, end, first, last: p });
  });
  return parts;
}

function rangeAt(list, word) {
  let lo = 0;
  let hi = list.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (list[mid].start <= word) lo = mid;
    else hi = mid - 1;
  }
  return list.length ? lo : -1;
}
/** The part (a "chapter" for the reading page) a word is in. */
export const partAt = (doc, word) => Math.max(0, rangeAt(doc.parts, word));
/** The chapter a word is in, -1 when the document has none. */
export const chapterAt = (doc, word) => rangeAt(doc.chapters, word);
/** For buildTimeline: one chapter for the whole text when it has none. */
export const chapterLengths = (doc) => (doc.chapters.length ? doc.chapters.map((c) => ({ words: c.end - c.start })) : [{ words: doc.words.length }]);

/** One part as the reading page wants it (page/chapter.js, kind "text"). */
export function partBlocks(doc, part) {
  const { first, last } = doc.parts[part];
  const out = [];
  for (let i = first; i < last; i++) {
    const p = doc.paragraphs[i];
    if (p.kind === "math") {
      const tex = equationParagraph(p.text);
      out.push({ kind: "math", tex, show: tex !== null ? equationText(tex) : p.text });
      continue;
    }
    const parts = [];
    let at = 0;
    for (let m = nextEquation(p.text, 0); m; m = nextEquation(p.text, m.end)) {
      if (m.start > at) parts.push(p.text.slice(at, m.start));
      parts.push({ tex: m.tex, show: equationText(m.tex), ...(m.display ? { display: true } : {}) });
      at = m.end;
    }
    if (!parts.length) out.push({ kind: p.kind, text: p.text });
    else {
      if (at < p.text.length) parts.push(p.text.slice(at));
      out.push({ kind: p.kind, parts });
    }
  }
  return out;
}

// ---- which language it is in ------------------------------------------------------------------

const COMMON = {
  en: "the of and to in is that for with as are this be by on from we which it an can not",
  it: "di che la il è per una un in con non del della le si sono dei nel come da più questo",
  de: "der die und das ist von mit den für auf ein eine dem nicht im zu des sich wird auch werden",
  fr: "de la le et les des est une un dans que pour en par sur du qui avec pas sont cette",
  es: "de la que el en y los las del se por con una para es un como más al sus este",
  pt: "de que o a e do da em um para os uma com não no na se por mais as dos",
  nl: "de het een van en in is dat op te met voor zijn niet aan er ook als bij door",
};
const COMMON_SETS = Object.entries(COMMON).map(([lang, list]) => [lang, new Set(list.split(" "))]);
const SCRIPTS = [
  ["ru", 0x0400, 0x04ff], ["el", 0x0370, 0x03ff], ["he", 0x0590, 0x05ff], ["ar", 0x0600, 0x06ff], ["hi", 0x0900, 0x097f], ["bn", 0x0980, 0x09ff],
  ["ta", 0x0b80, 0x0bff], ["ja", 0x3040, 0x30ff], ["ko", 0xac00, 0xd7af], ["zh", 0x4e00, 0x9fff],
];

/**
 * The language of a text, for the voice and the page: "en", "it", …, or null
 * when it can't be told. Looks at 1 500 words from the middle on (the start
 * of a paper is names and addresses).
 */
export function detectLanguage(words) {
  const from = Math.max(0, Math.min(Math.floor(words.length / 3), words.length - 1500));
  const sample = words.slice(from, from + 1500);
  if (!sample.length) return null;
  const letters = SCRIPTS.map(() => 0);
  let latin = 0;
  const hits = COMMON_SETS.map(() => 0);
  const different = COMMON_SETS.map(() => new Set());
  for (const raw of sample) {
    const w = raw.toLowerCase();
    COMMON_SETS.forEach(([, set], i) => {
      if (!set.has(w)) return;
      hits[i] += 1;
      different[i].add(w);
    });
    const c = raw.charCodeAt(raw.length >> 1);
    if ((c >= 65 && c <= 122) || (c >= 0xc0 && c <= 0x24f)) latin += 1;
    else {
      const k = SCRIPTS.findIndex(([, a, b]) => c >= a && c <= b);
      if (k >= 0) letters[k] += 1;
    }
  }
  const script = letters.indexOf(Math.max(...letters));
  if (letters[script] > latin) return letters[7] * 10 > letters[script] ? "ja" : SCRIPTS[script][0];
  const order = hits.map((n, i) => [n, i]).sort((a, b) => b[0] - a[0] || a[1] - b[1]);
  const [best, i] = order[0];
  // (not one word many times: "y" is Spanish, and an axis)
  return different[i].size >= 3 && best >= sample.length * 0.08 && best >= order[1][0] * 1.15 ? COMMON_SETS[i][0] : null;
}
