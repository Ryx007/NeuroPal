// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// The words of one EPUB chapter without a page. The reading page counts them
// itself (page/frame.js, tokenize) and its count is the one that rules; this one
// is for when there is no page: with the screen off a web view gets no commands,
// and the voice still has to go on into the next chapter. It must say the same
// as the page (e2e/books.test.mjs compares every case) and as the server, which
// counts chapters when a book arrives (neuropal-backend/src/services/epubWords.js).
//
//   chapterTokens(xhtml) → { words, kinds, pids, glue, quiet }
//     kinds   "w" a word, "eq" an equation, "img" a picture or drawing
//     pids    the paragraph of each word
//     glue    words that go on the one before without a space: "un" + "likely"
//     quiet   [from, to] ranges that count but aren't read aloud: text the markup
//             hides, and the little numbers that point to notes. What a book's
//             stylesheet hides only the page knows.
//
// One pass over the string, no regular expression that can backtrack.

const NAMED = {
  amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: "\u00a0", ensp: "\u2002", emsp: "\u2003", thinsp: "\u2009",
  shy: "\u00ad", zwnj: "\u200c", zwj: "\u200d", ndash: "–", mdash: "—", hellip: "…", bull: "•", middot: "·", prime: "′", Prime: "″",
  lsquo: "‘", rsquo: "’", sbquo: "‚", ldquo: "“", rdquo: "”", bdquo: "„", laquo: "«", raquo: "»", lsaquo: "‹", rsaquo: "›",
  copy: "©", reg: "®", trade: "™", deg: "°", plusmn: "±", times: "×", divide: "÷", minus: "−", micro: "µ", para: "¶", sect: "§", dagger: "†", Dagger: "‡",
  euro: "€", pound: "£", yen: "¥", cent: "¢", frac12: "½", frac14: "¼", frac34: "¾", sup1: "¹", sup2: "²", sup3: "³", ordf: "ª", ordm: "º", iexcl: "¡", iquest: "¿",
  Agrave: "À", Aacute: "Á", Acirc: "Â", Atilde: "Ã", Auml: "Ä", Aring: "Å", AElig: "Æ", Ccedil: "Ç", Egrave: "È", Eacute: "É", Ecirc: "Ê", Euml: "Ë",
  Igrave: "Ì", Iacute: "Í", Icirc: "Î", Iuml: "Ï", Ntilde: "Ñ", Ograve: "Ò", Oacute: "Ó", Ocirc: "Ô", Otilde: "Õ", Ouml: "Ö", Oslash: "Ø", Ugrave: "Ù", Uacute: "Ú", Ucirc: "Û", Uuml: "Ü", szlig: "ß",
  agrave: "à", aacute: "á", acirc: "â", atilde: "ã", auml: "ä", aring: "å", aelig: "æ", ccedil: "ç", egrave: "è", eacute: "é", ecirc: "ê", euml: "ë",
  igrave: "ì", iacute: "í", icirc: "î", iuml: "ï", ntilde: "ñ", ograve: "ò", oacute: "ó", ocirc: "ô", otilde: "õ", ouml: "ö", oslash: "ø", ugrave: "ù", uacute: "ú", ucirc: "û", uuml: "ü", yuml: "ÿ", oelig: "œ", OElig: "Œ", scaron: "š", Scaron: "Š",
  alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ε", zeta: "ζ", eta: "η", theta: "θ", iota: "ι", kappa: "κ", lambda: "λ", mu: "μ", nu: "ν", xi: "ξ", pi: "π", rho: "ρ", sigma: "σ", tau: "τ", phi: "φ", chi: "χ", psi: "ψ", omega: "ω",
  Gamma: "Γ", Delta: "Δ", Theta: "Θ", Lambda: "Λ", Pi: "Π", Sigma: "Σ", Phi: "Φ", Psi: "Ψ", Omega: "Ω", infin: "∞", part: "∂", nabla: "∇", sum: "∑", prod: "∏", int: "∫", radic: "√", asymp: "≈", ne: "≠", equiv: "≡", le: "≤", ge: "≥", rarr: "→", larr: "←", harr: "↔", lang: "⟨", rang: "⟩",
};

function decode(text) {
  if (!text.includes("&")) return text;
  return text.replace(/&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([A-Za-z][A-Za-z0-9]{1,31}));/g, (all, dec, hex, name) => {
    if (name) return Object.prototype.hasOwnProperty.call(NAMED, name) ? NAMED[name] : all;
    const n = dec ? parseInt(dec, 10) : parseInt(hex, 16);
    return n > 0 && n <= 0x10ffff && !(n >= 0xd800 && n <= 0xdfff) ? String.fromCodePoint(n) : "\ufffd";
  });
}

// The end of a tag that starts at `lt`, minding quoted attribute values.
function tagEnd(s, lt) {
  let quote = 0;
  for (let i = lt + 1; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (quote) {
      if (c === quote) quote = 0;
    } else if (c === 34 || c === 39) quote = c;
    else if (c === 62) return i;
  }
  return -1;
}

const finders = {};
const attribute = (tag, name) => {
  finders[name] ??= new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, "i");
  const m = finders[name].exec(tag);
  return m ? decode(m[1] ?? m[2]) : "";
};

// Where the element whose tag ended at `from` is closed (its own kind can be
// inside it: an svg in an svg).
function closing(s, name, from) {
  const re = new RegExp(`<(/?)(?:[A-Za-z][\\w.-]*:)?${name}(?=[\\s/>])`, "gi");
  re.lastIndex = from;
  let depth = 1;
  for (let m = re.exec(s); m; m = re.exec(s)) {
    const gt = tagEnd(s, m.index);
    if (gt < 0) return s.length;
    if (m[1]) depth -= 1;
    else if (s[gt - 1] !== "/") depth += 1;
    if (depth === 0) return gt + 1;
    re.lastIndex = gt + 1;
  }
  return s.length;
}

const SILENT = new Set(["script", "style", "noscript", "template"]);
const VOID = new Set(["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]);
const BLOCK = /^(?:p|div|li|h[1-6]|blockquote|figcaption|td|th|dt|dd|pre|section|article|aside)$/;
const HIDDEN = /(?:^|;)\s*(?:display\s*:\s*none|visibility\s*:\s*hidden)/i;

export function chapterTokens(xhtml) {
  const s = String(xhtml);
  const words = [];
  const kinds = [];
  const pids = [];
  const glue = [];
  const quiet = [];
  const stack = []; // the elements around: { name, block, silent, sup, link }
  let made = 0; // blocks so far; 0 is the body
  let lastBlock = null;
  let pid = -1;
  let open = false; // the text just before ended in the middle of a word

  const around = () => stack[stack.length - 1];
  const enter = () => {
    const block = around()?.block ?? 0;
    if (block === lastBlock) return;
    lastBlock = block;
    pid += 1;
    open = false;
  };
  const add = (word, kind) => {
    if (around()?.silent) {
      const last = quiet[quiet.length - 1];
      if (last && last[1] === words.length - 1) last[1] = words.length;
      else quiet.push([words.length, words.length]);
    }
    words.push(word);
    kinds.push(kind);
    pids.push(pid);
  };
  const text = (from, to) => {
    const t = decode(s.slice(from, to));
    const found = t.match(/\S+/g);
    if (!found) {
      if (t) open = false;
      return;
    }
    enter();
    if (open && /^\S/.test(t)) glue.push(words.length);
    for (const w of found) add(w, "w");
    open = /\S$/.test(t);
  };
  const atom = (equation) => {
    enter();
    open = false;
    add(equation ? "[equation]" : "[image]", equation ? "eq" : "img");
  };

  const body = /<body\b/i.exec(s);
  let i = 0;
  if (body) {
    const e = tagEnd(s, body.index);
    i = e > 0 ? e + 1 : s.length;
  }
  while (i < s.length) {
    const lt = s.indexOf("<", i);
    if (lt < 0) {
      text(i, s.length);
      break;
    }
    const next = s[lt + 1];
    if (!next || !/[A-Za-z/!?]/.test(next)) {
      text(i, lt + 1); // a bare "<" is text
      i = lt + 1;
      continue;
    }
    if (lt > i) text(i, lt);
    if (s.startsWith("<!--", lt)) {
      const e = s.indexOf("-->", lt + 4);
      i = e < 0 ? s.length : e + 3;
      continue;
    }
    const gt = next === "!" || next === "?" ? s.indexOf(">", lt) : tagEnd(s, lt);
    if (gt < 0) break;
    i = gt + 1;
    if (next === "!" || next === "?") continue;
    const tag = s.slice(lt, gt + 1);
    const name = /^<\/?([A-Za-z][^\s/>]*)/.exec(tag)?.[1].toLowerCase().replace(/^(?:m|mml|svg):/, "");
    if (next === "/") {
      if (name === "body") break;
      let k = stack.length - 1;
      while (k >= 0 && stack[k].name !== name) k -= 1;
      if (k >= 0) stack.length = k;
      continue;
    }
    if (name === "br") {
      open = false;
      continue;
    }
    if (name === "img") {
      atom(/math/i.test(attribute(tag, "class")));
      continue;
    }
    if (name === "svg" || name === "math") {
      atom(name === "math" || /math/i.test(attribute(tag, "class")));
      if (!tag.endsWith("/>")) i = closing(s, name, i);
      continue;
    }
    if (tag.endsWith("/>") || VOID.has(name)) continue;
    if (SILENT.has(name)) {
      const close = new RegExp(`</${name}\\s*>`, "ig");
      close.lastIndex = i;
      const m = close.exec(s);
      i = m ? m.index + m[0].length : s.length;
      continue;
    }
    const outer = around();
    if (tag.length === name.length + 2) {
      // <p>, <em>: nothing in it to look at
      stack.push({ name, block: BLOCK.test(name) ? (made += 1) : (outer?.block ?? 0), silent: Boolean(outer?.silent) || (name === "sup" && Boolean(outer?.link)), sup: name === "sup" || Boolean(outer?.sup), link: Boolean(outer?.link) });
      continue;
    }
    const sup = name === "sup" || Boolean(outer?.sup);
    const link = (name === "a" && /\shref\s*=/i.test(tag)) || Boolean(outer?.link);
    const silent =
      Boolean(outer?.silent) ||
      // the little number that points to a note
      (name === "a" && sup) ||
      (name === "sup" && link) ||
      /(?:^|\s)noteref(?:\s|$)/.test(attribute(tag, "epub:type")) ||
      attribute(tag, "role") === "doc-noteref" ||
      /\shidden(?=[\s=/>])/i.test(tag) ||
      HIDDEN.test(attribute(tag, "style"));
    stack.push({ name, block: BLOCK.test(name) ? (made += 1) : (outer?.block ?? 0), silent, sup, link });
  }
  return { words, kinds, pids, glue, quiet };
}
