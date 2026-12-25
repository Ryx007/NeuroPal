"use client";
// A number with −, + and a slider between them: the buttons for exact steps
// (and for anyone who can't drag), the slider for big ones.
import { useId, type CSSProperties } from "react";
import { MinusIcon } from "../reader/icons";
import { PlusIcon } from "./icons";
import styles from "./common.module.css";

export function Stepper({
  label,
  value,
  min,
  max,
  step,
  show,
  say = show,
  onChange,
}: {
  label: string;
  value: number;
  min: number;
  max: number;
  step: number;
  /** The value in words, for the eye and … */
  show: (v: number) => string;
  /** … for a screen reader, where that needs more. */
  say?: (v: number) => string;
  onChange: (v: number) => void;
}) {
  const id = useId();
  const set = (v: number) => onChange(Math.min(max, Math.max(min, Math.round(v / step) * step)));
  return (
    <div className={styles.stepper}>
      <div className={styles.stepperHead}>
        <span id={id} className="np-label">
          {label}
        </span>
        <span className={styles.stepperValue}>{show(value)}</span>
      </div>
      <button type="button" className="np-icon-btn" aria-label={`${label}: less`} aria-disabled={value <= min || undefined} onClick={() => value > min && set(value - step)}>
        <MinusIcon />
      </button>
      <input
        type="range"
        className="np-range"
        style={{ "--fill": (value - min) / (max - min) } as CSSProperties}
        aria-labelledby={id}
        aria-valuetext={say(value)}
        min={min}
        max={max}
        step={step}
        value={value}
        onChange={(e) => set(Number(e.target.value))}
      />
      <button type="button" className="np-icon-btn" aria-label={`${label}: more`} aria-disabled={value >= max || undefined} onClick={() => value < max && set(value + step)}>
        <PlusIcon />
      </button>
    </div>
  );
}
