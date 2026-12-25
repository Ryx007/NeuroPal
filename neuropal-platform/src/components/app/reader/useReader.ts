"use client";
// The open reader for the components around the page, and slices of its state
// (a component re-renders only when what it selected changed).
import { createContext, useContext, useEffect, useState, useSyncExternalStore, type RefObject } from "react";
import { chapterOf, pageText, type Annotation } from "@/lib/neuropal/reader/core";
import type { Book } from "@/lib/neuropal/reader/books";
import type { Reader, ReaderState } from "@/lib/neuropal/reader/reader";

export const ReaderContext = createContext<Reader | null>(null);

export function useReader(): Reader {
  const r = useContext(ReaderContext);
  if (!r) throw new Error("useReader must be used inside the reader");
  return r;
}

/** Select something that stays the same object until it changes: a field of the state, a string, a number. */
export function useReading<T>(select: (s: ReaderState) => T): T {
  const r = useReader();
  const get = () => select(r.state);
  return useSyncExternalStore(r.subscribe, get, get);
}

/** null when the server's tools (Ask, Study) can be used on this document; else why not. */
export function useUnavailable(what: string): string | null {
  const status = useReading((s) => s.doc?.status);
  if (status === "ready") return null;
  return status === "failed" ? `${what} needs the document’s text, and it couldn’t be prepared. “Try again” in the library starts it anew.` : `${what} works as soon as the document is prepared.`;
}

/** An element's inner size, 0 × 0 until it was measured. */
export function useSize(ref: RefObject<HTMLElement | null>): { width: number; height: number } {
  const [size, setSize] = useState({ width: 0, height: 0 });
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const ro = new ResizeObserver(() => {
      const width = Math.round(el.clientWidth);
      const height = Math.round(el.clientHeight);
      setSize((was) => (was.width === width && was.height === height ? was : { width, height }));
    });
    ro.observe(el);
    return () => ro.disconnect();
  }, [ref]);
  return size;
}

/** "Page 12 of 210, chapter 2: Correlation functions" */
export function placeText(book: Book, position: number): string {
  const title = book.hasChapters ? book.chapterTitle(position) : "";
  const page = pageText(book.timeline, book.pages, position);
  if (!title) return page;
  return /^(?:\d|[ivxlc]+[. ]|chapter|part|section|appendix|capitolo|parte)/i.test(title) ? `${page}, ${title}` : `${page}, chapter ${chapterNumber(book, position)}: ${title}`;
}

const chapterNumber = (book: Book, position: number) => {
  if (book.kind === "text") return chapterOf(book.timeline, position) + 1;
  let n = 0;
  for (const c of book.contents) if (c.depth === 0 && c.position !== null && c.position <= position) n += 1;
  return Math.max(1, n);
};

/** Colour names, said with every mark: never colour alone. */
export const COLOUR_NAMES: Record<NonNullable<Annotation["color"]>, string> = { yellow: "Yellow", green: "Green", blue: "Blue", pink: "Pink" };
