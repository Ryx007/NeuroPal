"use client";
// "How are you right now?": one 0–100 track in three equal regions, and their
// words below it as buttons. The region the knob rests in is the state; the
// exact level is kept too.
//   pointer   drag the knob, or press anywhere on the track: saves on release
//   words     one press, the middle of that region
//   keys      arrows ±5, Page Up/Down ±10, Home/End: the knob moves at once,
//             and the level is saved a second after the last step (or when
//             the focus leaves), so that nobody checks in as Overwhelmed on
//             the way to 70
import { useEffect, useId, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent } from "react";
import type { NervousState } from "@/lib/neuropal/day";
import { STATE_INFO, STATE_ORDER, StateGlyph } from "./bits";
import styles from "./checkin.module.css";

/** Region edges at 33.5 and 66.5, so the 0–100 number always agrees with the region. */
const EDGES = [0.335, 0.665] as const;
const MIDDLE: Record<NervousState, number> = { green: 0.17, yellow: 0.5, red: 0.83 };
const KEY_STEPS: Record<string, number> = { ArrowRight: 5, ArrowUp: 5, ArrowLeft: -5, ArrowDown: -5, PageUp: 10, PageDown: -10 };
const STEP_SAVE_MS = 1000;
const KNOB = 32;

const clamp01 = (x: number) => Math.min(1, Math.max(0, x));
const toValue = (pos: number) => Math.round(clamp01(pos) * 100);
const regionOf = (pos: number): 0 | 1 | 2 => (pos < EDGES[0] ? 0 : pos < EDGES[1] ? 1 : 2);
const stateAt = (pos: number): NervousState => STATE_ORDER[regionOf(clamp01(pos))];

/** Where the knob rests: the exact level when it agrees with the state, else the region's middle; null before any check-in. */
function levelFor(state: NervousState | null, level: number | null): number | null {
  if (!state) return null;
  const exact = typeof level === "number" && Number.isFinite(level) ? clamp01(level) : null;
  return exact !== null && stateAt(exact) === state ? exact : MIDDLE[state];
}

export interface CheckInSliderProps {
  state: NervousState | null;
  level: number | null;
  /** The question above it. */
  labelledBy: string;
  /** `byKeys`: stepped with the keyboard, so more steps may follow. */
  onCommit: (state: NervousState, level: number, byKeys: boolean) => void;
}

export function CheckInSlider({ state, level, labelledBy, onCommit }: CheckInSliderProps) {
  const id = useId();
  const saved = levelFor(state, level);
  const [drag, setDrag] = useState<number | null>(null);
  // Key steps not saved yet, tied to the check-in they started from: one made
  // elsewhere meanwhile (a word, another device) wins.
  const [stepped, setStepped] = useState<{ v: number; from: number | null } | null>(null);
  const waiting = useRef<{ v: number; from: number | null; timer: number } | null>(null);
  const now = useRef({ saved, onCommit });
  useEffect(() => {
    now.current = { saved, onCommit };
  });

  const steps = stepped && stepped.from === saved ? stepped.v : null;
  const pos = drag ?? (steps !== null ? steps / 100 : saved);
  const region = pos === null ? null : regionOf(pos);
  const value = pos === null ? null : toValue(pos);

  const drop = () => {
    window.clearTimeout(waiting.current?.timer);
    waiting.current = null;
    setStepped(null);
  };
  const flush = () => {
    const w = waiting.current;
    if (!w) return;
    drop();
    const { saved, onCommit } = now.current;
    // Something else checked in meanwhile, or stepped away and back: nothing to save.
    if (w.from !== saved || (saved !== null && toValue(saved) === w.v)) return;
    onCommit(stateAt(w.v / 100), w.v / 100, true);
  };
  // Steps still waiting when the slider goes away are saved, not lost.
  const last = useRef(flush);
  useEffect(() => {
    last.current = flush;
  });
  useEffect(() => () => last.current(), []);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const at = steps ?? (saved !== null ? toValue(saved) : 50);
    const to = e.key in KEY_STEPS ? at + KEY_STEPS[e.key] : e.key === "Home" ? 0 : e.key === "End" ? 100 : null;
    if (to === null) return;
    e.preventDefault();
    const v = Math.min(100, Math.max(0, to));
    const from = waiting.current ? waiting.current.from : saved;
    window.clearTimeout(waiting.current?.timer);
    waiting.current = { v, from, timer: window.setTimeout(() => last.current(), STEP_SAVE_MS) };
    setStepped({ v, from });
  };

  const at = (e: PointerEvent<HTMLDivElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return r.width > KNOB ? clamp01((e.clientX - r.left - KNOB / 2) / (r.width - KNOB)) : 0.5;
  };

  return (
    <div className={styles.control}>
      <div
        role="slider"
        tabIndex={0}
        aria-labelledby={labelledBy}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={value ?? 50}
        aria-valuetext={region === null ? "Not answered yet" : `${STATE_INFO[STATE_ORDER[region]].word}, ${value}`}
        aria-describedby={`${id}-hint`}
        className={styles.slider}
        data-region={region ?? undefined}
        data-dragging={drag !== null || undefined}
        style={{ "--pos": pos ?? 0.5 } as CSSProperties}
        onKeyDown={onKeyDown}
        onBlur={flush}
        onPointerDown={(e) => {
          if (e.pointerType === "mouse" && e.button !== 0) return;
          drop();
          e.currentTarget.setPointerCapture(e.pointerId);
          setDrag(at(e));
        }}
        onPointerMove={(e) => {
          if (drag !== null) setDrag(at(e));
        }}
        onPointerUp={(e) => {
          if (drag === null) return;
          const p = toValue(at(e)) / 100;
          setDrag(null);
          onCommit(stateAt(p), p, false);
        }}
        // The browser took the gesture (a scroll): back to what is saved.
        onPointerCancel={() => setDrag(null)}
      >
        <span className={styles.track} aria-hidden="true">
          {STATE_ORDER.map((s) => (
            <span key={s} data-state={s} />
          ))}
        </span>
        <span className={styles.knob} aria-hidden="true">
          {region === null ? null : <StateGlyph shape={STATE_INFO[STATE_ORDER[region]].shape} size={12} />}
        </span>
      </div>
      <p id={`${id}-hint`} className="np-sr-only">
        The arrow keys move it in steps of 5. It is saved a second after your last step.
      </p>
      <div role="group" aria-labelledby={labelledBy} className={styles.words}>
        {STATE_ORDER.map((s, i) => (
          <button
            key={s}
            type="button"
            data-state={s}
            aria-pressed={region === i}
            onClick={() => {
              drop();
              onCommit(s, MIDDLE[s], false);
            }}
          >
            <StateGlyph shape={STATE_INFO[s].shape} size={12} />
            {STATE_INFO[s].word}
          </button>
        ))}
      </div>
    </div>
  );
}
