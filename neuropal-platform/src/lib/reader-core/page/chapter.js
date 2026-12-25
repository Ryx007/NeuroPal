// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// One chapter as a complete document for an iframe's srcdoc: the book's own
// XHTML (sanitised) or a text document's paragraphs (built by the runtime
// from plain data), our style sheet, and the runtime (frame.js).
//
// THE BOUNDARY is the Content-Security-Policy that comes before any of the
// book's markup, together with sandbox="allow-scripts" (no allow-same-origin):
//   - only our runtime runs (it carries this chapter's random nonce); the
//     book's scripts, inline handlers and javascript: URLs never do;
//   - the book's CSS, images, fonts and media load only from the server they
//     came from (and data:/blob:), so nothing can send a ticket elsewhere;
//   - no forms, frames, fetches, workers, objects or foreign <base>;
//   - no Referer at all.
// The frame's origin is opaque: it can't reach the app, its storage or its
// session. The tag stripping below is a second layer, not the boundary.
import { HIGHLIGHTS, warmColor, wordSpacing } from "../index.js";

/** JSON for a <script> body: no "<", U+2028 or U+2029 can end or break it. */
const scriptJson = (v) => JSON.stringify(v).replace(/</g, "\\u003c").replace(/\u2028/g, "\\u2028").replace(/\u2029/g, "\\u2029");
const attr = (s) => String(s).replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const styleText = (s) => String(s || "").replace(/<\/style/gi, "<\\/style").replace(/<!--/g, "");

export function randomNonce() {
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, "0")).join("");
}

function originOf(href) {
  try {
    const u = new URL(href);
    return u.protocol === "http:" || u.protocol === "https:" ? u.origin : null;
  } catch {
    return null;
  }
}

// ---- the book's markup ------------------------------------------------------------

/** Without its DOCTYPE: an XML parser would act on what is declared there. */
function withoutDoctype(source) {
  const at = source.slice(0, 5000).search(/<!doctype/i);
  if (at < 0) return source;
  const gt = source.indexOf(">", at);
  const open = source.indexOf("[", at);
  const end = open !== -1 && open < gt ? source.indexOf("]>", open) + 1 : gt;
  return end > 0 ? source.slice(0, at) + source.slice(end + 1) : source;
}

/** &nbsp; &eacute; … as numbers: XML itself knows only five names. */
function numberedEntities(source, parser) {
  const names = new Set();
  for (const m of source.matchAll(/&([A-Za-z][A-Za-z0-9]{1,31});/g)) if (names.size < 3000) names.add(m[1]);
  for (const k of ["amp", "lt", "gt", "quot", "apos"]) names.delete(k);
  if (!names.size) return source;
  const list = [...names];
  const cells = parser.parseFromString(list.map((n) => `<i>&${n};</i>`).join(""), "text/html").querySelectorAll("i");
  const value = new Map(list.map((n, i) => [n, [...(cells[i]?.textContent || "")].map((c) => `&#${c.codePointAt(0)};`).join("")]));
  return source.replace(/&([A-Za-z][A-Za-z0-9]{1,31});/g, (all, n) => {
    const v = value.get(n);
    // (a name HTML doesn't know either stays as text)
    return v === undefined || v.startsWith("&#38;") ? (names.has(n) ? `&amp;${n};` : all) : v;
  });
}

// A book's <img name="body"> or <form name="createElement"> stands in for the
// document's own thing of that name, so a book's document is only asked past them.
const rootOf = (doc) => Object.getOwnPropertyDescriptor(Document.prototype, "documentElement").get.call(doc);

const VOID_TAGS = /^(?:area|base|br|col|embed|hr|img|input|link|meta|param|source|track|wbr)$/i;

/** The chapter as a document: read as the XHTML it is, else as HTML the way browsers forgive it. */
function parseBook(xhtml) {
  const parser = new DOMParser();
  const source = withoutDoctype(String(xhtml).replace(/^\ufeff/, ""));
  const ok = (d) => rootOf(d)?.localName === "html" && !Document.prototype.getElementsByTagName.call(d, "parsererror").length;
  let doc = parser.parseFromString(source, "application/xhtml+xml");
  if (!ok(doc)) doc = parser.parseFromString(numberedEntities(source, parser), "application/xhtml+xml");
  if (!ok(doc)) {
    // Closed tags like <title/> would swallow what follows when read as HTML.
    const spelled = source.replace(/<([A-Za-z][A-Za-z0-9:-]*)((?:\s[^<>]*)?)\/>/g, (all, tag, attrs) => (VOID_TAGS.test(tag) ? all : `<${tag}${attrs}></${tag}>`));
    doc = parser.parseFromString(spelled, "text/html");
  }
  return doc;
}

const KNOWN_NAMESPACE = /^http:\/\/www\.w3\.org\/(?:2000\/svg|1998\/Math\/MathML|1999\/xhtml)$/;

// (names compared in lower case: <META> read as XML is no <meta>, and then
// written out as HTML it is)
const GONE = /^(?:script|base|meta|iframe|frame|frameset|object|embed|applet|portal|noscript)$/i;
const ADDRESS = /^(?:href|src|xlink:href|action|formaction|data|poster|background|srcset)$/i;
const ACTS = /^\s*(?:javascript|vbscript|data:text\/html|data:application\/xhtml)/i;

/**
 * The book's markup as plain HTML, without anything that could act. (What
 * keeps it from acting is the content policy; this is the second layer.)
 * Everything here takes time in proportion to the chapter's length.
 */
function cleanBook(xhtml) {
  const parsed = parseBook(xhtml);
  // Into an HTML document, so that it is written out as HTML.
  const html = document.implementation.createHTMLDocument("");
  const root = html.importNode(rootOf(parsed), true);
  html.replaceChild(root, html.documentElement);
  const gone = [];
  const prefixed = [];
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT);
  for (let el = walker.currentNode; el; el = walker.nextNode()) {
    if (GONE.test(el.localName) || (/^link$/i.test(el.localName) && !/(?:^|\s)stylesheet(?:\s|$)/i.test(el.getAttribute("rel") || ""))) {
      gone.push(el);
      continue;
    }
    if (el.prefix && KNOWN_NAMESPACE.test(el.namespaceURI)) prefixed.push(el);
    // (an <a name> is a place to go to; these would hide the document's own names)
    if (/^(?:img|form)$/i.test(el.localName)) el.removeAttribute("name");
    for (const name of el.getAttributeNames()) {
      if (/^on/i.test(name) || /^(?:srcdoc|ping|autofocus|autoplay|contenteditable|nonce|target)$/i.test(name) || /^data-np-/i.test(name)) el.removeAttribute(name);
      else if (ADDRESS.test(name) && ACTS.test(el.getAttribute(name) || "")) el.removeAttribute(name);
    }
  }
  for (const el of gone) el.remove();
  // <svg:svg> and <m:math>: Chrome and WebKit would write the prefix out, and as
  // HTML that is an unknown element with the drawing's text in it.
  for (const el of prefixed) {
    const plain = document.createElementNS(el.namespaceURI, el.localName);
    for (const a of [...el.attributes]) plain.setAttributeNS(a.namespaceURI, a.name, a.value);
    plain.append(...el.childNodes);
    el.replaceWith(plain);
  }
  return root.outerHTML;
}

/**
 * @param {object} c
 * @param {number} c.index        the chapter's number
 * @param {"epub"|"text"} c.kind
 * @param {string} [c.xhtml]      EPUB: the chapter file as the server sent it
 * @param {string} [c.base]       EPUB: absolute URL of its folder (ticket in the path)
 * @param {{page:(string|number), anchor?:string}[]} [c.anchors] printed pages in it
 * @param {object[]} [c.blocks]   text: paragraphs (see frame.js build)
 * @param {string} [c.heading]    text: a title that isn't part of the words
 * @param {string} [c.lang]
 * @param {string} [c.title]
 * @param {{parent:string, key?:string, runtime:string, mathCss?:string, noHighlightApi?:boolean}} env
 */
export function chapterDocument(c, env) {
  const nonce = randomNonce();
  const epub = c.kind === "epub";
  const origin = epub ? originOf(c.base) : null;
  if (epub && !origin) throw new Error("The book’s address isn’t valid.");
  const from = origin ? `${origin} ` : "";
  const csp = [
    "default-src 'none'",
    `script-src 'nonce-${nonce}'`,
    `style-src ${from}'unsafe-inline'`,
    `img-src ${from}data: blob:`,
    `font-src ${from}data:`,
    `media-src ${epub ? `${from}data: blob:` : "'none'"}`,
    `base-uri ${origin || "'none'"}`,
    "form-action 'none'",
    "frame-src 'none'",
    "child-src 'none'",
    "worker-src 'none'",
    "connect-src 'none'",
    "object-src 'none'",
  ].join("; ");
  const written = epub ? /<html\b[^>]*?\s(?:xml:)?lang\s*=\s*["']([A-Za-z]{2,3}(?:-[A-Za-z0-9]{1,8})*)["']/i.exec(c.xhtml) : null;
  const lang = written ? written[1] : /^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*$/.test(c.lang || "") ? c.lang : "en";
  const config = {
    parent: env.parent,
    key: env.key || "",
    chapter: c.index,
    kind: epub ? "epub" : "text",
    ...(epub ? { anchors: (c.anchors || []).map((a) => ({ page: a.page, anchor: a.anchor || null })) } : { blocks: c.blocks || [], heading: c.heading || "" }),
    ...(env.noHighlightApi ? { noHighlightApi: true } : {}),
  };
  // Ours goes first: the parser files it into <head> before a single byte of
  // the book (whose own <html>/<head> tags then merge into ours).
  return (
    `<!doctype html><html lang="${attr(lang)}"><head><meta charset="utf-8">` +
    `<meta http-equiv="Content-Security-Policy" content="${attr(csp)}">` +
    `<meta name="referrer" content="no-referrer">` +
    (origin ? `<base href="${attr(c.base)}">` : "") +
    `<meta name="viewport" content="width=device-width, initial-scale=1">` +
    `<title>${attr(c.title || "Chapter")}</title>` +
    // (not CSS yet: frame.js takes the type out of it first)
    (env.mathCss ? `<style id="np-mathcss" type="text/x-np">${styleText(env.mathCss)}</style>` : "") +
    `<style id="np-style"></style>` +
    `<script type="application/json" id="np-config">${scriptJson(config)}</script>` +
    `<script nonce="${nonce}">${env.runtime}</script>` +
    (epub ? cleanBook(c.xhtml) : "</head><body></body></html>")
  );
}

// ---- the style sheet -------------------------------------------------------------

const cssColor = (c, fallback = "inherit") => (/^#[0-9a-f]{6}$/i.test(String(c || "").trim()) ? String(c).trim() : fallback);

/** A font-family list without var(), urls or anything that isn't a name. */
export function safeFontFamily(family) {
  if (!family) return null;
  const parts = String(family)
    .split(",")
    .map((p) => p.trim())
    .filter((p) => p && !/^var\(/i.test(p))
    .map((p) => p.replace(/[^A-Za-z0-9 "'_-]/g, ""))
    .filter(Boolean);
  return parts.length ? parts.join(", ") : null;
}

const mix = (c, pct) => `color-mix(in srgb, ${c} ${pct}%, transparent)`;

/**
 * @param {object} s     settings (normalizeReaderSettings)
 * @param {object} look  { colours: {background,text,dim,link,accent,accentInk}, dark, warmth, fontFamily }
 * @param {object} l     what frame.js gets as its layout
 */
export function frameStyle(s, look, l, kind) {
  const warm = (c, d) => cssColor(warmColor(cssColor(c, d), look.warmth || 0), d);
  const k = look.colours || {};
  const bg = warm(k.background, "#FFFFFF");
  const fg = warm(k.text, "#1A1A1A");
  const dim = warm(k.dim, fg);
  const link = warm(k.link, fg);
  const accent = cssColor(k.accent, "#1B5EA8");
  const accentInk = cssColor(k.accentInk, "#FFFFFF");
  const family = safeFontFamily(look.fontFamily);
  const font = family ? `font-family: ${family} !important;` : "";
  const lh = s.lineHeight;
  // A picture may fill a page, less a line: one that fills it to the last
  // pixel would push an empty page out behind it.
  const pictureHeight = Math.max(100, l.height - l.top - l.bottom - Math.round(s.size * 1.4));
  const spacing = s.letterSpacing > 0 ? `letter-spacing: ${s.letterSpacing}em !important; word-spacing: ${wordSpacing(s.letterSpacing)}em !important;` : "";
  const justify = s.align === "justify";
  const hyphens = justify ? "-webkit-hyphens: auto; hyphens: auto;" : "-webkit-hyphens: manual; hyphens: manual;";

  // A plate for pictures drawn in black on nothing.
  const plate = look.dark ? warm("#F1EFEB") : "transparent";

  const box = l.scroll
    ? `
html { overflow-x: hidden !important; overflow-y: auto !important; height: auto !important; touch-action: pan-y; }
body { width: auto !important; max-width: ${l.columnWidth + 2 * l.margin}px !important; height: auto !important; margin: 0 auto !important;
  padding: ${l.top + 8}px ${l.margin}px ${l.bottom + 40}px !important; columns: auto !important; }`
    : `
html { overflow: hidden !important; height: 100% !important; touch-action: none; }
body { width: ${l.columns * l.columnWidth + (l.columns - 1) * l.gap + 2 * l.margin}px !important; max-width: none !important; height: ${l.height}px !important;
  margin: 0 !important; padding: ${l.top}px ${l.margin}px ${l.bottom}px !important;
  column-width: ${l.columnWidth}px !important; column-count: ${l.columns} !important; column-gap: ${l.gap}px !important; column-fill: auto !important; column-rule: 0 !important; }`;

  return `
html { margin: 0 !important; padding: 0 !important; background: ${bg} !important; color-scheme: ${look.dark ? "dark" : "light"}; scrollbar-width: none;
  -webkit-text-size-adjust: 100%; text-size-adjust: 100%; overscroll-behavior: none; -webkit-tap-highlight-color: transparent; }
html::-webkit-scrollbar { display: none; }
body { box-sizing: border-box !important; min-height: 0 !important; border: 0 !important; float: none !important; position: static !important; overflow: visible !important;
  background: transparent !important; orphans: 2; widows: 2; overflow-wrap: break-word; outline: none; }
${box}
html, body { color: ${fg} !important; font-size: ${s.size}px !important; line-height: ${lh} !important; }
body { ${spacing} ${hyphens} ${font} }
body p, body div, body li, body td, body th, body blockquote, body span, body dd, body dt, body em, body strong, body i, body b { color: ${fg} !important; ${font} }
body p, body div, body li, body blockquote, body dd, body dt { line-height: ${lh} !important; }
body h1, body h2, body h3, body h4, body h5, body h6 { color: ${fg} !important; ${font} line-height: 1.25 !important; break-after: avoid; -webkit-column-break-after: avoid; break-inside: avoid; -webkit-hyphens: manual; hyphens: manual; }
/* A heading stays with its text. Only Chrome keeps to "break-after: avoid":
   elsewhere a heading asks for the room of the next lines and gives it back.
   (Its own words are in a span then, see holdText in frame.js.) */
body :is(h1, h2, h3, h4, h5, h6)::after { content: "" !important; display: block !important; visibility: hidden !important; float: none !important; position: static !important;
  padding: 0 !important; border: 0 !important; height: var(--np-after) !important; margin: 0 0 calc(-1 * var(--np-after)) !important; }
body { --np-after: ${3 * lh + 1}rem; }
body :is(h1, h2, h3, h4, h5, h6):has(+ :is(h1, h2, h3, h4, h5, h6)) { --np-after: ${5 * lh + 3}rem; }
body a, body a * { color: ${link} !important; }
${
  kind === "text"
    ? ""
    : `
/* The text gets our colours, so what the publisher put behind it has to go: a
   white box would hold white words in a dark look. Boxes keep a thin edge. */
body *:not([data-np-ui]) { background-color: transparent !important; background-image: none !important; box-shadow: none !important; text-shadow: none !important; }
body aside, body pre { border: 1px solid ${mix(dim, 40)} !important; border-radius: 6px; padding: .5em .75em !important; }
body img:not([data-np-math]), body svg:not([data-np-math]) { background-color: ${plate} !important; }
/* Equations as pictures are black on white or on nothing: they take the
   page's colours. */
body img[data-np-math], body svg[data-np-math] { background-color: transparent !important; ${look.dark ? "filter: invert(1) hue-rotate(180deg); mix-blend-mode: screen;" : "mix-blend-mode: multiply;"} }
`
}
body a[href] { text-decoration: underline; text-underline-offset: .15em; }
body pre, body code { white-space: pre-wrap !important; overflow-wrap: anywhere; }
body img, body svg, body video { max-width: 100% !important; max-height: ${pictureHeight}px !important; object-fit: contain; break-inside: avoid; }
body [data-np-big] { display: block !important; margin-left: auto !important; margin-right: auto !important; }
body img, body video, body svg[viewBox][width] { height: auto; }
body table { max-width: 100% !important; }
body table[data-np-tight], body table[data-np-tight] * { overflow-wrap: anywhere !important; white-space: normal !important; min-width: 0 !important; }
body figure, body tr { break-inside: avoid; }
${justify ? "[data-np-align] { text-align: justify !important; }" : "[data-np-align=j] { text-align: start !important; }"}
${
  kind === "text"
    ? `
body > p { margin: 0 0 .95em; text-align: ${justify ? "justify" : "start"}; }
body > h2 { font-size: 1.28em; font-weight: 700; margin: 1.5em 0 .6em; }
body > h2:first-child, .np-title + h2 { margin-top: 0; }
.np-title { font-size: 1.5em; font-weight: 700; margin: 0 0 1em; }
.np-display { text-align: center; margin: 1.1em 0; break-inside: avoid; overflow: hidden; padding: .15em 0; }
.np-math { white-space: nowrap; }
.np-display .np-math { white-space: normal; }
span.np-display { display: block; }
.np-math .katex { font-size: 1.08em; }`
    : ""
}
${HIGHLIGHTS.map((h) => {
  const fill = warm(look.dark ? h.dark : h.light);
  const ink = warm(look.dark ? h.inkDark : h.ink);
  return `::highlight(np-${h.name}) { background-color: ${fill}; color: ${fg}; text-decoration: underline ${h.underline} ${ink} 2px; text-underline-offset: .22em; }
.np-note-${h.name} { background: ${ink}; }
.np-box.np-${h.name} { background: ${fill}; border-bottom: 2px ${h.underline} ${ink}; }`;
}).join("\n")}
::highlight(np-sentence) { background-color: ${mix(accent, 20)}; }
::highlight(np-word) { background-color: ${accent}; color: ${accentInk}; text-decoration: underline ${accentInk} 2px; text-underline-offset: .18em; }
::highlight(np-word-idle) { background-color: ${mix(accent, 24)}; text-decoration: underline ${accent} 2px; text-underline-offset: .18em; }
::highlight(np-selection) { background-color: ${mix(accent, 34)}; }
::highlight(np-flash) { background-color: ${mix(accent, 46)}; text-decoration: underline ${accent} 3px; }
::selection { background: ${mix(accent, 34)}; }
.np-el-on, .np-flash-el { outline: 3px solid ${accent} !important; outline-offset: 3px; border-radius: 3px; }
html.np-paused .np-el-on { outline-style: dashed !important; }
#np-end { display: block !important; height: 0 !important; width: 1px !important; margin: 0 !important; padding: 0 !important; }
#np-pad { position: absolute !important; top: 0; width: 1px; height: 1px; display: none; pointer-events: none; }
#np-boxes { position: absolute !important; left: 0; top: 0; width: 0; height: 0; }
.np-box { position: absolute; pointer-events: none; mix-blend-mode: ${look.dark ? "screen" : "multiply"}; border-radius: 2px; }
.np-box.np-word { background: ${mix(accent, 55)}; } .np-box.np-word-idle, .np-box.np-sentence { background: ${mix(accent, 22)}; }
.np-box.np-selection { background: ${mix(accent, 34)}; } .np-box.np-flash { background: ${mix(accent, 46)}; }
.np-note { position: absolute !important; width: 11px; height: 11px; border-radius: 6px 6px 6px 0; box-shadow: 0 0 0 2px ${bg}; pointer-events: none; }
#np-ruler { position: fixed !important; display: none; pointer-events: none; border-radius: 6px; box-shadow: 0 0 0 200vmax ${mix(bg, 72)}; outline: 1px solid ${mix(dim, 40)}; z-index: 2; }
.np-handle { position: absolute !important; display: none; width: 44px; margin-left: -22px; height: calc(var(--np-line, 24px) + 30px); touch-action: none; z-index: 3; }
.np-handle::before { content: ""; position: absolute; left: 21px; top: 0; width: 2px; height: var(--np-line, 24px); background: ${accent}; }
.np-handle::after { content: ""; position: absolute; left: 12px; top: calc(var(--np-line, 24px) - 1px); width: 20px; height: 20px; border-radius: 50%; background: ${accent}; box-shadow: 0 0 0 2px ${bg}; }
.np-handle-start::after { border-top-right-radius: 0; left: 1px; } .np-handle-end::after { border-top-left-radius: 0; left: 22px; }
@media (forced-colors: active) {
  ::highlight(np-word), ::highlight(np-word-idle), ::highlight(np-flash) { background-color: Highlight; color: HighlightText; }
  #np-ruler { display: none !important; }
}
`;
}
