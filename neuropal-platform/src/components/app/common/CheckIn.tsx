"use client";
// The check-in, on Home and with Pal: the question with its slider, or, once
// answered, one line that says how someone is, with Change. Overwhelmed puts
// the calming steps right there.
import { useEffect, useId, useRef, useState } from "react";
import { currentState, hhmm, lastCheckin, recordCheckin, type DayData, type NervousState } from "@/lib/neuropal/day";
import { announce } from "./announce";
import { openCalm } from "./appNav";
import { STATE_INFO, StateGlyph, stateTintClass } from "./bits";
import { CheckInSlider } from "./CheckInSlider";
import { LeafIcon } from "./icons";
import styles from "./checkin.module.css";

/** A word was pressed. Kept out here: Home may lay itself out anew and start this over. */
const refocus = { wanted: false };

export function CheckIn({ day, now }: { day: DayData; now: Date }) {
  const id = useId();
  const [changing, setChanging] = useState(false);
  const change = useRef<HTMLButtonElement>(null);
  const state = currentState(day, now);
  const folded = state !== null && !changing;
  const at = new Date(lastCheckin(day)?.at ?? now);

  // What was pressed goes away when this folds: the focus moves on to Change.
  useEffect(() => {
    if (!folded || !refocus.wanted) return;
    refocus.wanted = false;
    change.current?.focus();
  }, [folded]);

  const commit = (s: NervousState, level: number, byKeys: boolean) => {
    // Stepping with the keys isn't over yet: it folds when the focus leaves.
    setChanging(byKeys);
    refocus.wanted = !byKeys;
    recordCheckin(s, level);
    announce(`Checked in: ${STATE_INFO[s].word}.`);
  };

  return (
    <section
      className={styles.checkIn}
      aria-labelledby={`${id}-title`}
      onBlur={(e) => {
        if (changing && state !== null && !e.currentTarget.contains(e.relatedTarget)) setChanging(false);
      }}
    >
      {folded ? (
        <>
          <h2 id={`${id}-title`} className="np-sr-only">
            How you are
          </h2>
          <p className={styles.answer}>
            <StateGlyph shape={STATE_INFO[state].shape} size={14} className={stateTintClass(state)} />
            <span>
              <b>{STATE_INFO[state].word}</b> since {hhmm({ hour: at.getHours(), minute: at.getMinutes() })}
            </span>
            <button ref={change} type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => setChanging(true)}>
              Change<span className="np-sr-only"> how you are</span>
            </button>
          </p>
        </>
      ) : (
        <>
          <h2 id={`${id}-title`} className="np-heading">
            How are you right now?
          </h2>
          <CheckInSlider state={state} level={day.level} labelledBy={`${id}-title`} onCommit={commit} />
        </>
      )}
      {state === "red" ? (
        <button type="button" className={styles.calm} onClick={openCalm}>
          <LeafIcon />
          Open the calming steps
        </button>
      ) : null}
    </section>
  );
}
