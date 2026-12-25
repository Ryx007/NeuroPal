"use client";
// One next step and why, with Do it and Something else.
import { useId, useRef } from "react";
import type { DayData } from "@/lib/neuropal/day";
import { palSay, type PalLook } from "@/lib/neuropal/look";
import { PalAvatar } from "../common/PalAvatar";
import { useSuggestion } from "./useSuggestion";
import styles from "./pal.module.css";

export function SuggestionCard({ pal, day, face = false }: { pal: PalLook; day: DayData; /** Pal beside it, where nothing else says whose idea this is. */ face?: boolean }) {
  const id = useId();
  const other = useRef<HTMLButtonElement>(null);
  const { suggestion: s, done, what, act, other: next } = useSuggestion(pal, day);
  return (
    <section className={`np-panel ${styles.suggestion}`} aria-labelledby={id}>
      <div className={styles.suggestionTop}>
        {face ? <PalAvatar pal={pal} size={44} label={pal.name} /> : null}
        <div aria-live="polite" aria-atomic="true">
          <h2 id={id} className="np-heading">
            {s.title}
          </h2>
          <p className="np-muted">{done ? palSay(pal, "ack") : s.why}</p>
        </div>
      </div>
      <div className={styles.actions}>
        {done ? null : (
          <button
            type="button"
            className="np-btn"
            onClick={() => {
              act();
              // The pressed button goes away: the focus moves on.
              if (s.action.type === "ack") other.current?.focus();
            }}
          >
            Do it<span className="np-sr-only">: {what}</span>
          </button>
        )}
        <button ref={other} type="button" className="np-btn np-btn--ghost" onClick={next}>
          Something else
        </button>
      </div>
    </section>
  );
}
