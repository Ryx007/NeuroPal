"use client";
// Search in this document. The words and the list stay while the reader is
// open (they are the reader's, not this panel's).
import { useEffect, useRef, useState } from "react";
import { CloseIcon } from "@/components/app/common/icons";
import { CalmLine } from "@/components/app/common/HelpLines";
import { looksLikeOwnCrisis } from "@/lib/neuropal/crisis";
import { pageLabelAt } from "@/lib/neuropal/reader/core";
import { SearchIcon } from "./icons";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

export function SearchPanel({ onGo }: { onGo: () => void }) {
  const r = useReader();
  const search = useReading((s) => s.search);
  const book = useReading((s) => s.book);
  const [text, setText] = useState(search.query);
  const timer = useRef(0);
  const input = useRef<HTMLInputElement>(null);
  const list = useRef<HTMLOListElement>(null);

  useEffect(() => {
    input.current?.select();
    // Back to where the list was left.
    list.current?.querySelector('[aria-current="true"]')?.scrollIntoView({ block: "center" });
    return () => window.clearTimeout(timer.current);
  }, []);

  if (!book) return null;
  const look = (q: string, ms: number) => {
    setText(q);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => void r.find(q), ms);
  };
  const { hits } = search;
  return (
    <>
      <form
        role="search"
        className={styles.searchForm}
        onSubmit={(e) => {
          e.preventDefault();
          look(text, 0);
        }}
      >
        <SearchIcon />
        <input
          ref={input}
          type="text"
          inputMode="search"
          enterKeyHint="search"
          autoComplete="off"
          aria-label="Words to look for"
          placeholder="Words to look for"
          maxLength={200}
          value={text}
          data-autofocus
          onChange={(e) => look(e.target.value, book.kind === "epub" ? 500 : 250)}
        />
        {text ? (
          <button
            type="button"
            className="np-icon-btn"
            aria-label="Clear the search"
            onClick={() => {
              look("", 0);
              input.current?.focus();
            }}
          >
            <CloseIcon />
          </button>
        ) : null}
      </form>
      <div className={styles.scrollPart}>
        {looksLikeOwnCrisis(text) ? <CalmLine /> : null}
        {search.error ? <p role="alert">{search.error}</p> : null}
        {hits && !search.busy ? (
          <p className="np-label">{hits.length === 0 ? "Nothing found. Fewer or shorter words find more." : `${hits.length}${search.more ? " or more" : ""} ${hits.length === 1 ? "place" : "places"}`}</p>
        ) : null}
        {hits?.length ? (
          <ol ref={list} className={styles.rows} aria-busy={search.busy || undefined}>
            {hits.map((h, i) => {
              const chapter = book.hasChapters ? book.chapterTitle(h.start) : "";
              return (
                <li key={h.start}>
                  <button
                    type="button"
                    className={styles.row}
                    aria-current={i === search.at ? "true" : undefined}
                    onClick={() => {
                      r.openHit(i);
                      onGo();
                    }}
                  >
                    <span className={styles.rowText}>
                      <span className={styles.rowQuote}>
                        {h.before} <b>{h.match}</b> {h.after}
                      </span>
                      <span className={styles.rowMeta}>
                        {chapter ? `${chapter}, ` : ""}page {pageLabelAt(book.timeline, book.pages, h.start)}
                      </span>
                    </span>
                  </button>
                </li>
              );
            })}
          </ol>
        ) : null}
      </div>
    </>
  );
}
