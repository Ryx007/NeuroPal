// The files of an EPUB: which ones a chapter names, and a saved chapter with its
// saved styles and pictures put inside it. The reading page can't read this
// phone's files, so styles go in as <style> and pictures as data: addresses.
import { getBookText } from "../services/network";
import { readBookFile } from "./offline";

const MISSING = "<html><head><title></title></head><body><p>This part is missing from the book’s file.</p></body></html>";
/** A chapter from the server. One that its book names and doesn't have is a page that says so: reading goes on after it. */
export const chapterText = (id, href) =>
  getBookText(id, href).catch((e) => {
    if (e.status !== 404) throw e;
    return MISSING;
  });

const decode = (s) => {
  try {
    return decodeURIComponent(s);
  } catch {
    return s;
  }
};

/** "../images/a.png" named in "Text/ch1.xhtml" → "images/a.png"; null when it leads out of the book. */
function pathFrom(from, ref) {
  const path = String(ref).split(/[?#]/)[0];
  if (!path || /^[a-z][a-z0-9+.-]*:|^\/\//i.test(ref)) return null;
  const parts = path.startsWith("/") ? [] : from.split("/").slice(0, -1);
  for (const p of path.split("/")) {
    if (p === "..") parts.pop();
    else if (p && p !== ".") parts.push(decode(p));
  }
  return parts.join("/") || null;
}

// Every quantifier has an end: without one, a book with "@import x" and a few
// thousand spaces after it held up the whole app for seconds.
const REFERENCE = /(\s(?:src|xlink:href|href|poster)\s{0,20}=\s{0,20})("([^"]*)"|'([^']*)')/g;
const CSS_URL = /url\(\s{0,20}(?:"([^"]{0,2000})"|'([^']{0,2000})'|([^'")\s]{0,2000}))\s{0,20}\)/g;
const CSS_IMPORT = /@import\s{1,20}(?:url\(\s{0,20})?(?:"([^"]{0,2000})"|'([^']{0,2000})'|([^'")\s;]{1,2000}))(?:\s{0,20}\))?([^;]{0,500});/g;
const LINK = /<link\b[^>]{0,4000}>/gi;
const PICTURE_OR_STYLE = /\.(?:css|png|jpe?g|gif|webp|svg|avif)$/i;
const isStyle = (path) => /\.css$/i.test(path);
const plain = (ref) => ref.replace(/&amp;/g, "&");

/** The files a chapter (or a style sheet) needs to look right. */
export function filesIn(from, source) {
  const out = new Set();
  const add = (ref) => {
    const path = pathFrom(from, plain(ref));
    if (path) out.add(path);
  };
  if (isStyle(from)) {
    for (const rule of [CSS_URL, CSS_IMPORT]) for (const m of source.matchAll(rule)) add(m[1] ?? m[2] ?? m[3] ?? "");
  } else {
    for (const m of source.matchAll(REFERENCE)) {
      const ref = m[3] ?? m[4] ?? "";
      if (PICTURE_OR_STYLE.test(ref.split(/[?#]/)[0])) add(ref);
    }
  }
  return [...out];
}

const inMedia = (css, media) => (media.trim() ? `@media ${media.trim()} {\n${css}\n}` : css);
const attribute = (tag, name) => {
  const m = new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)')`, "i").exec(tag);
  return m?.[1] ?? m?.[2] ?? "";
};

/**
 * @param room how many bytes of pictures and fonts may go in. With a connection
 *   the rest comes from the server; without one there is no other way.
 */
export async function withSavedFiles(record, href, xhtml, room) {
  let left = room;
  const picture = async (path) => {
    const size = record.files[path]?.size ?? Infinity;
    if (size > left) return null;
    left -= size;
    return readBookFile(record, path, { asData: true });
  };
  const sheet = async (path, depth) => {
    const css = depth < 4 ? await readBookFile(record, path) : null;
    if (css === null) return null;
    const inside = await loadAll(filesIn(path, css), depth + 1);
    const get = (ref) => inside.get(pathFrom(path, ref) ?? "");
    return css
      .replace(CSS_IMPORT, (all, a, b, c, media = "") => {
        const text = get(a ?? b ?? c ?? "");
        return text === undefined ? all : inMedia(text, media);
      })
      .replace(CSS_URL, (all, a, b, c) => {
        const url = get(a ?? b ?? c ?? "");
        return url === undefined ? all : `url("${url}")`;
      });
  };
  const loadAll = async (paths, depth) => {
    const out = new Map();
    for (const path of paths) {
      if (!record.files[path]) continue;
      const data = await (isStyle(path) ? sheet(path, depth) : picture(path));
      if (data !== null) out.set(path, data);
    }
    return out;
  };

  const files = await loadAll(filesIn(href, xhtml), 0);
  if (!files.size) return xhtml;
  const fileFor = (ref) => files.get(pathFrom(href, plain(ref)) ?? "");
  return xhtml
    .replace(LINK, (tag) => {
      const rel = attribute(tag, "rel");
      const css = /\bstylesheet\b/i.test(rel) && !/\balternate\b/i.test(rel) ? fileFor(attribute(tag, "href")) : undefined;
      return css === undefined ? tag : `<style>${inMedia(css, attribute(tag, "media")).replace(/<\/(style)/gi, "<\\/$1")}</style>`;
    })
    .replace(REFERENCE, (all, name, _quoted, a, b) => {
      const url = fileFor(a ?? b ?? "");
      return url?.startsWith("data:") ? `${name}"${url}"` : all;
    });
}
