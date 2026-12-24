"use client";
// One document: a cover with its title under it, or a row of the list.
import Link from "next/link";
import { memo, useRef, useState, type CSSProperties, type PointerEvent as Press } from "react";
import { docFacts } from "@/lib/neuropal/reader/docFacts";
import type { NPDocument } from "@/lib/neuropal/types";
import { readerHref } from "../common/appNav";
import { Cover } from "../common/Cover";
import { CheckIcon } from "../common/icons";
import { DocMenu, type DocAction } from "./DocMenu";
import styles from "./library.module.css";

interface Props {
  doc: NPDocument;
  wpm: number;
  view: "covers" | "list";
  saved: boolean;
  /** Choosing several: a tap ticks instead of opening. */
  chosen: boolean | null;
  onChoose: (id: string) => void;
  onAction: (doc: NPDocument, a: DocAction | "retry") => void;
}

export const DocItem = memo(function DocItem({ doc, wpm, view, saved, chosen, onChoose, onAction }: Props) {
  const f = docFacts(doc, wpm);
  const [held, setHeld] = useState(0);
  const hold = useRef({ timer: 0, x: 0, y: 0, done: false });

  const down = (e: Press) => {
    if (e.pointerType === "mouse" || chosen !== null) return;
    hold.current = {
      x: e.clientX,
      y: e.clientY,
      done: false,
      timer: window.setTimeout(() => {
        hold.current.done = true;
        navigator.vibrate?.(12);
        setHeld((n) => n + 1);
      }, 480),
    };
  };
  const stop = () => window.clearTimeout(hold.current.timer);
  const move = (e: Press) => {
    if (Math.hypot(e.clientX - hold.current.x, e.clientY - hold.current.y) > 9) stop();
  };

  const inside = (
    <>
      <Cover doc={doc} className={f.preparing || f.failed ? styles.dimmed : undefined} />
      <span className={styles.words}>
        <span className={styles.docTitle}>{f.title}</span>
        {f.author ? <span className={styles.docAuthor}>{f.author}</span> : null}
        <span className={styles.docLine}>
          {f.finished ? <CheckIcon /> : null}
          {f.line}
          {saved ? <span className="np-sr-only">, saved on this device</span> : null}
        </span>
        <span className={styles.progress} style={{ "--read": f.preparing ? (doc.progress ?? 0) : f.read } as CSSProperties} data-none={(!f.preparing && (f.read === 0 || f.finished)) || undefined} aria-hidden="true" />
      </span>
    </>
  );

  return (
    <li className={styles.doc} data-view={view} data-chosen={chosen || undefined}>
      {chosen !== null ? (
        <label className={styles.docLink}>
          <input type="checkbox" className={styles.tick} checked={chosen} onChange={() => onChoose(f.id)} aria-label={f.title} />
          {inside}
        </label>
      ) : (
        <Link
          href={readerHref(f.id)}
          className={styles.docLink}
          onPointerDown={down}
          onPointerMove={move}
          onPointerUp={stop}
          onPointerCancel={stop}
          onContextMenu={(e) => hold.current.done && e.preventDefault()}
          onClick={(e) => {
            if (hold.current.done) e.preventDefault();
            hold.current.done = false;
          }}
        >
          {inside}
        </Link>
      )}
      {chosen === null ? <DocMenu facts={f} saved={saved} openSignal={held} onAction={(a) => onAction(doc, a)} /> : null}
      {f.failed && chosen === null ? (
        <p className={styles.failed}>
          {f.failed}{" "}
          <button type="button" onClick={() => onAction(doc, "retry")}>
            Try again
          </button>
        </p>
      ) : null}
    </li>
  );
});
