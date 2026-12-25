"use client";
// Contents: chapters, bookmarks, and highlights with their notes.
import { useEffect, useRef, useState } from "react";
import { announce } from "@/components/app/common/announce";
import { CheckIcon, EditIcon, TrashIcon } from "@/components/app/common/icons";
import { Tabs } from "@/components/app/common/Tabs";
import { HIGHLIGHTS, pageLabelAt, type Annotation, type HighlightColour } from "@/lib/neuropal/reader/core";
import type { Book } from "@/lib/neuropal/reader/books";
import { ShareIcon } from "./icons";
import { COLOUR_NAMES, useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

type Part = "chapters" | "bookmarks" | "notes";
/** The tab that was open last, for as long as this page is. */
let lastPart: Part = "chapters";

export function ContentsPanel({ onGo }: { onGo: () => void }) {
  const [part, setPart] = useState<Part>(lastPart);
  const book = useReading((s) => s.book);
  if (!book) return null;
  return (
    <Tabs
      label="Contents"
      tabs={[
        { id: "chapters", label: "Chapters" },
        { id: "bookmarks", label: "Bookmarks" },
        { id: "notes", label: "Notes" },
      ]}
      value={part}
      onChange={(p) => setPart((lastPart = p))}
      className={styles.scrollPart}
    >
      {part === "chapters" ? <Chapters book={book} onGo={onGo} /> : part === "bookmarks" ? <Bookmarks book={book} onGo={onGo} /> : <Notes book={book} onGo={onGo} />}
    </Tabs>
  );
}

function Chapters({ book, onGo }: { book: Book; onGo: () => void }) {
  const r = useReader();
  const list = useRef<HTMLOListElement>(null);
  const rows = book.contents;
  const current = useReading((s) => {
    let hit = -1;
    rows.forEach((c, i) => {
      if (c.position !== null && c.position <= s.position) hit = i;
    });
    return hit;
  });
  useEffect(() => {
    list.current?.querySelector('[aria-current="location"]')?.scrollIntoView({ block: "center" });
  }, []);
  if (!book.hasChapters) return <p className="np-muted">This document has no chapters.</p>;
  return (
    <ol ref={list} className={styles.rows}>
      {rows.map((c, i) => {
        // Read: the next chapter of its rank or above has begun.
        const next = rows.findIndex((x, k) => k > i && x.depth <= c.depth && x.position !== null);
        const read = next > 0 && next <= current;
        return (
          <li key={i}>
            <button
              type="button"
              className={styles.row}
              style={{ paddingInlineStart: `${0.75 + c.depth * 1.125}rem` }}
              aria-current={i === current ? "location" : undefined}
              disabled={c.position === null}
              onClick={() => {
                if (c.position === null) return;
                r.go(c.position);
                onGo();
              }}
            >
              <span className={styles.rowText}>{c.title}</span>
              {read ? (
                <>
                  <CheckIcon />
                  <span className="np-sr-only">, read</span>
                </>
              ) : null}
              <span className={styles.rowPage}>
                <span className="np-sr-only">, page </span>
                {c.page}
              </span>
            </button>
          </li>
        );
      })}
    </ol>
  );
}

const byPlace = (a: Annotation, b: Annotation) => a.wordStart - b.wordStart;

function Bookmarks({ book, onGo }: { book: Book; onGo: () => void }) {
  const r = useReader();
  const marks = useReading((s) => s.marks);
  const items = marks.filter((a) => a.kind === "bookmark").sort(byPlace);
  if (!items.length) return <p className="np-muted">No bookmarks yet. The bookmark button above the page adds one, and so does a tap on the page’s top right corner.</p>;
  return (
    <ol className={styles.rows}>
      {items.map((a) => (
        <li key={a.id} className={styles.markRow}>
          <button
            type="button"
            className={styles.row}
            onClick={() => {
              r.go(a.wordStart);
              onGo();
            }}
          >
            <span className={styles.rowText}>
              <b>Page {a.page ?? pageLabelAt(book.timeline, book.pages, a.wordStart)}</b>
              <span className={styles.rowQuote}>{a.excerpt || book.chapterTitle(a.wordStart)}</span>
            </span>
          </button>
          <button type="button" className="np-icon-btn" aria-label={`Remove the bookmark on page ${a.page ?? ""}`} onClick={() => r.remove(a.id)}>
            <TrashIcon />
          </button>
        </li>
      ))}
    </ol>
  );
}

function Notes({ book, onGo }: { book: Book; onGo: () => void }) {
  const r = useReader();
  const marks = useReading((s) => s.marks);
  const [only, setOnly] = useState<HighlightColour | null>(null);
  const all = marks.filter((a) => a.kind === "highlight").sort(byPlace);
  const used = HIGHLIGHTS.filter((h) => all.some((a) => a.color === h.name));
  const colour = only && used.some((h) => h.name === only) ? only : null;
  const items = colour ? all.filter((a) => a.color === colour) : all;

  const save = () => {
    const url = URL.createObjectURL(new Blob([r.notesMarkdown()], { type: "text/markdown;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `${book.title.replace(/[\\/:*?"<>|]+/g, " ").trim().slice(0, 80) || "Notes"} - notes.md`;
    a.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 10000);
    announce("Notes saved as a file.");
  };

  if (!marks.length) return <p className="np-muted">No highlights yet. Select some words on the page to colour them or to write a note.</p>;
  return (
    <>
      <div className={styles.notesTop}>
        {used.length > 1 ? (
          <div role="group" aria-label="Show one colour" className={styles.dots}>
            {used.map((h) => (
              <button key={h.name} type="button" className={styles.dotButton} aria-pressed={colour === h.name} aria-label={h.label} title={h.label} onClick={() => setOnly(colour === h.name ? null : h.name)}>
                <span className={styles.dot} data-colour={h.name} />
              </button>
            ))}
          </div>
        ) : null}
        <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={save} title="Highlights, notes and bookmarks as Markdown">
          <ShareIcon />
          Export
        </button>
      </div>
      {items.length ? (
        <ol className={styles.rows}>
          {items.map((a) => (
            <li key={a.id} className={styles.markRow}>
              <button
                type="button"
                className={styles.row}
                onClick={() => {
                  r.go(a.wordStart, { flash: [a.wordStart, a.wordEnd] });
                  onGo();
                }}
              >
                <span className={styles.dot} data-colour={a.color} aria-hidden="true" />
                <span className={styles.rowText}>
                  <span className={styles.rowQuote}>{a.excerpt}</span>
                  {a.note ? <span className={styles.rowNote}>{a.note}</span> : null}
                  <span className={styles.rowMeta}>
                    {a.color ? COLOUR_NAMES[a.color] : ""}, page {a.page ?? pageLabelAt(book.timeline, book.pages, a.wordStart)}
                  </span>
                </span>
              </button>
              <button type="button" className="np-icon-btn" aria-label={a.note ? "Edit the note" : "Write a note"} title={a.note ? "Edit the note" : "Write a note"} onClick={() => r.openNote(a.id)}>
                <EditIcon />
              </button>
              <button type="button" className="np-icon-btn" aria-label="Remove the highlight" title="Remove the highlight" onClick={() => r.remove(a.id)}>
                <TrashIcon />
              </button>
            </li>
          ))}
        </ol>
      ) : (
        <p className="np-muted">Only bookmarks here so far.</p>
      )}
    </>
  );
}
