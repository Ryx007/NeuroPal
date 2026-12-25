// How the title stands on a drawn cover (Cover.jsx). Android cuts a word that is
// wider than the line in two, and never breaks after a dash (it leaves that to
// its hyphenation, which is off). So a dash gets a place to break behind it, and
// the type gets smaller until the widest piece fits.

const ROOM = 172; // for a line, in a cover 200 wide
const HEIGHT = 118;
const AUTHOR = 20;
const FULL = 20;
const LEAST = 11; // below this a word may be cut after all

const DASH = /(\S[-‐–—/])(?=\S)/g;
// Scripts that break between their letters by themselves.
const LOOSE = /[\u0E00-\u0EFF\u1000-\u109F\u1780-\u17FF\u2E80-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\uFF00-\uFFEF]/;
// The widest each letter is in any of the display faces (theme/fonts.js), in ems.
const WIDTHS = [
  [/[ijlI.,:;'’!|]/, 0.34],
  [/[frt()/-]/, 0.46],
  [/[aceksvxzL127–äéèàçå]/, 0.6],
  [/[mwGMOQW—æœ]/, 1],
  [/[A-EHKNP-SUVXY&]/, 0.77],
  [/[\u0020-\u024F]/, 0.66],
];
const widthOf = (c) => WIDTHS.find(([which]) => which.test(c))?.[1] ?? 1;

/** { text, size, lines }: `size` in a cover 200 wide; a line is 1.2 times as high. */
export function coverTitle(title, hasAuthor = false) {
  const text = String(title ?? "").replace(DASH, "$1\u200B");
  let widest = 0;
  for (const piece of text.split(/[\s\u200B]+/)) {
    let width = 0;
    for (const c of piece) {
      width = LOOSE.test(c) ? 0 : width + widthOf(c);
      widest = Math.max(widest, width);
    }
  }
  const size = Math.max(LEAST, Math.min(FULL, Math.floor((ROOM / (widest || 1)) * 10) / 10));
  return { text, size, lines: Math.floor((HEIGHT - (hasAuthor ? AUTHOR : 0)) / (size * 1.2)) };
}
