import { createContext, useContext, useSyncExternalStore } from "react";
import { useSelector } from "react-redux";

import { chapterOf, pageText, warmColor } from "../../reader-core/index";
import { pageLook, readerSettings } from "../../reader/settings";
import { usePalette } from "../../theme/ThemeProvider";

// The open reader (src/reader/session.js) for the components around the page,
// and slices of its state: a component renders again only when what it selected
// changed.
export const ReaderContext = createContext(null);
export const useReader = () => useContext(ReaderContext);

/** Select something that stays the same object until it changes: a field of the state, a string, a number. */
export function useReading(select) {
  const r = useReader();
  const get = () => select(r.state);
  return useSyncExternalStore(r.subscribe, get, get);
}

export const useSettings = () => useSelector(readerSettings);

/** The page's own colours, for what lies on it: { page, ink, dim, dark }. */
export function usePageColours() {
  const palette = usePalette();
  const { colours, warmth, dark } = pageLook(useSettings(), palette);
  return { page: warmColor(colours.background, warmth), ink: warmColor(colours.text, warmth), dim: warmColor(colours.dim, warmth), dark };
}

/** "Page 12 of 210, chapter 2: Correlation functions" */
export function placeText(book, position) {
  const page = pageText(book.timeline, book.pages, position);
  const title = book.hasChapters ? book.chapterTitle(position) : "";
  if (!title) return page;
  return /^(?:\d|[ivxlc]+[. ]|chapter|part|section|appendix|capitolo|parte)/i.test(title) ? `${page}, ${title}` : `${page}, chapter ${chapterNumber(book, position)}: ${title}`;
}
function chapterNumber(book, position) {
  if (book.kind === "text") return chapterOf(book.timeline, position) + 1;
  return Math.max(1, book.contents.filter((c) => c.depth === 0 && c.position !== null && c.position <= position).length);
}

/** null when the server's tools (Ask, Study) can be used on this document; else why not. */
export function useUnavailable(what) {
  const status = useReading((s) => s.doc?.status);
  const offline = useReading((s) => s.offline);
  if (offline) return `${what} needs a connection.`;
  if (status === "ready") return null;
  return status === "failed" ? `${what} needs the text to be prepared first. “Try again” in the library starts that.` : `${what} works as soon as the document is prepared.`;
}
