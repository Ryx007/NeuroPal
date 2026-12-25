// The files a book's chapter names: its pictures and style sheets, and where
// they lie.

/** Where a file named in a book's file lies: "../images/a.png" from "Text/ch1.xhtml" → "images/a.png". */
export function bookPath(from: string, ref: string): string | null {
  if (!ref || /^[a-z][a-z0-9+.-]*:|^\/\/|^#/i.test(ref)) return null;
  try {
    const u = new URL(ref, `http://book/${from.split("/").map(encodeURIComponent).join("/")}`);
    return u.pathname.slice(1).split("/").map(decodeURIComponent).join("/");
  } catch {
    return null;
  }
}

// Every quantifier has an end: without one, a book with "@import x" and a few
// thousand spaces after it held up the whole app for seconds.
export const REFERENCE = /(\s(?:src|xlink:href|href|poster)\s{0,20}=\s{0,20})("([^"]*)"|'([^']*)')/g;
export const CSS_URL = /url\(\s{0,20}(?:"([^"]{0,2000})"|'([^']{0,2000})'|([^'")\s]{0,2000}))\s{0,20}\)/g;
export const CSS_IMPORT = /@import\s{1,20}(?:url\(\s{0,20})?(?:"([^"]{0,2000})"|'([^']{0,2000})'|([^'")\s;]{1,2000}))(?:\s{0,20}\))?([^;]{0,500});/g;
export const LINK = /<link\b[^>]{0,4000}>/gi;
const PICTURE_OR_STYLE = /\.(?:css|png|jpe?g|gif|webp|svg|avif)$/i;

/** The files a chapter (or a style sheet) needs to look right. */
export function filesIn(from: string, source: string): string[] {
  const out = new Set<string>();
  const add = (ref: string) => {
    const path = bookPath(from, ref.replace(/&amp;/g, "&").split("#")[0]);
    if (path) out.add(path);
  };
  if (/\.css$/i.test(from)) {
    for (const rule of [CSS_URL, CSS_IMPORT]) for (const m of source.matchAll(rule)) add(m[1] ?? m[2] ?? m[3] ?? "");
  } else {
    for (const m of source.matchAll(REFERENCE)) {
      const ref = m[3] ?? m[4] ?? "";
      if (PICTURE_OR_STYLE.test(ref.split(/[?#]/)[0])) add(ref);
    }
  }
  return [...out];
}
