"use client";
// The bar above selected words (below them when there is no room): four
// colours, Note, Ask, Copy, More. The same bar opens on a highlight, with its
// colour ticked, its note, and Remove.
import { useLayoutEffect, useRef, useState } from "react";
import { CheckIcon, ChatIcon, TrashIcon } from "@/components/app/common/icons";
import { quoteForAsk } from "@/components/app/ask/state";
import { HIGHLIGHTS } from "@/lib/neuropal/reader/core";
import type { Selection } from "@/lib/neuropal/reader/reader";
import { CopyIcon, ListenIcon, MoreIcon, NoteIcon, SearchIcon, ShareIcon } from "./icons";
import { ExplainIcon } from "./study/icons";
import { explainNow } from "./study/state";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

export function SelectionBar({ width, height }: { width: number; height: number }) {
  const selection = useReading((s) => (s.panel === "note" || s.skim ? null : s.selection));
  return selection?.box ? <Bar key={`${selection.start}-${selection.end}-${selection.mark ?? ""}`} s={selection} width={width} height={height} /> : null;
}

function Bar({ s, width, height }: { s: Selection; width: number; height: number }) {
  const r = useReader();
  const ref = useRef<HTMLDivElement>(null);
  const [more, setMore] = useState(false);
  const [at, setAt] = useState<{ left: number; top: number } | null>(null);
  const mark = useReading((x) => (s.mark ? x.marks.find((a) => a.id === s.mark) : undefined));

  useLayoutEffect(() => {
    const el = ref.current;
    if (!el || !s.box) return;
    const { offsetWidth: w, offsetHeight: h } = el;
    // Under the words a finger still holds the handles: more room there.
    const over = s.box.top - h - 10;
    const under = s.box.bottom + 34;
    const top = over >= 8 ? over : under + h <= height - 8 ? under : Math.max(8, height - h - 8);
    setAt({ left: Math.min(width - w - 8, Math.max(8, (s.box.left + s.box.right) / 2 - w / 2)), top });
  }, [s, width, height, more, mark?.note]);

  const share = typeof navigator !== "undefined" && typeof navigator.share === "function";
  const leave = (then: () => void) => {
    r.dropSelection();
    then();
  };
  return (
    <div ref={ref} className={styles.selection} role="toolbar" aria-label={s.mark ? "Highlight" : "Selected words"} style={at ? { left: at.left, top: at.top } : { visibility: "hidden" }}>
      {mark?.note ? (
        <button type="button" className={styles.selectionNote} onClick={() => r.editNote()} aria-label={`Edit the note: ${mark.note}`}>
          {mark.note}
        </button>
      ) : null}
      <div className={styles.selectionColours}>
        {HIGHLIGHTS.map((h) => (
          <button key={h.name} type="button" className={styles.dotButton} aria-label={h.label} aria-pressed={mark ? mark.color === h.name : undefined} title={h.label} onClick={() => r.highlight(h.name)}>
            <span className={styles.dot} data-colour={h.name}>
              {mark?.color === h.name ? <CheckIcon /> : null}
            </span>
          </button>
        ))}
      </div>
      <div className={styles.selectionTools}>
        <button type="button" onClick={() => r.editNote()}>
          <NoteIcon />
          Note
        </button>
        <button
          type="button"
          onClick={() =>
            leave(() => {
              quoteForAsk(r.id, s.text);
              r.open("ask");
            })
          }
        >
          <ChatIcon />
          Ask
        </button>
        <button type="button" onClick={() => void r.copySelection()}>
          <CopyIcon />
          Copy
        </button>
        {s.mark ? (
          <button type="button" onClick={() => r.remove(s.mark as string)}>
            <TrashIcon />
            Remove
          </button>
        ) : null}
        <button type="button" aria-expanded={more} onClick={() => setMore(!more)}>
          <MoreIcon />
          More
        </button>
      </div>
      {more ? (
        <ul className={styles.menu}>
          <li>
            <button type="button" onClick={() => leave(() => r.listen(s.start))}>
              <ListenIcon />
              Read from here
            </button>
          </li>
          <li>
            <button
              type="button"
              onClick={() =>
                leave(() => {
                  explainNow(r.id, s.text, r.state.doc?.title ?? "");
                  r.open("study");
                })
              }
            >
              <ExplainIcon />
              Explain this
            </button>
          </li>
          <li>
            <button
              type="button"
              onClick={() =>
                leave(() => {
                  void r.find(s.text.split(/\s+/).slice(0, 12).join(" "));
                  r.open("search");
                })
              }
            >
              <SearchIcon />
              Search in this document
            </button>
          </li>
          {share ? (
            <li>
              <button type="button" onClick={() => leave(() => void navigator.share({ text: s.text }).catch(() => undefined))}>
                <ShareIcon />
                Share
              </button>
            </li>
          ) : null}
        </ul>
      ) : null}
    </div>
  );
}
