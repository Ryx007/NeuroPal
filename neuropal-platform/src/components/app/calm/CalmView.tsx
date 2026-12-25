"use client";
// The calming steps (DBT's TIPP: temperature, intense movement, paced
// breathing, paired relaxation). The whole screen, one step at a time, one
// colour, people to call always at the top. No connection, no sign-in.
// Shown over whatever is open (AppShell), or as a page of its own. That page is
// in the HTML: the numbers open without any script (<details>), and if the
// scripts don't come within a few seconds the other steps show below the first.
import { useEffect, useRef, useState } from "react";
import { useAppearance } from "@/components/AppearanceProvider";
import { skinAttributes } from "@/lib/appearance";
import { useHydrated } from "@/lib/store";
import { HelpLines } from "../common/HelpLines";
import { CloseIcon, PhoneIcon } from "../common/icons";
import styles from "./calm.module.css";

const STEPS = [
  {
    title: "Cold water",
    time: "About a minute",
    body: "Splash cold water on your face, or hold something cold to your eyes and cheeks. Cold slows the heart down.",
    caution: true,
  },
  {
    title: "Move hard",
    time: "Two minutes",
    body: "A short burst: jumping jacks, running on the spot, fast stairs. It uses up the extra energy in your body.",
    caution: true,
  },
  {
    title: "Breathe out slowly",
    time: "Four minutes",
    body: "In for 4, hold for 2, out for 6. A long breath out tells the body it is safe.",
    caution: false,
  },
  {
    title: "Tense and let go",
    time: "Three minutes",
    body: "Tense one group of muscles as hard as you can for 5 seconds, then let go completely. Then the next one.",
    caution: false,
  },
] as const;

export function CalmView({ onDone }: { onDone: () => void }) {
  const scripts = useHydrated();
  const [step, setStep] = useState(0);
  const { title, time, body, caution } = STEPS[step];
  const last = step === STEPS.length - 1;
  return (
    <div className={styles.calm}>
      <h1 className="np-sr-only">Calming steps</h1>
      <div className={styles.top}>
        <details className={styles.numbers}>
          <summary className={styles.people}>
            <PhoneIcon />
            Talk to someone
          </summary>
          <HelpLines />
        </details>
        <button type="button" className="np-icon-btn" aria-label="Close the calming steps" onClick={onDone}>
          <CloseIcon />
        </button>
      </div>

      <div className={styles.middle}>
        {/* Read out when the step changes; the focus stays on the buttons. */}
        <div className={styles.step} aria-live="polite" aria-atomic="true">
          <p className="np-sr-only">
            Step {step + 1} of {STEPS.length}
          </p>
          <h2 className="np-title">{title}</h2>
          <p className={styles.body}>{body}</p>
          <p className={styles.time}>
            {time}.{caution ? " Skip this one if you have a heart condition or it doesn’t feel safe." : ""}
          </p>
        </div>
        {step === 2 ? <Breathing /> : null}
        {scripts ? null : (
          <ol className={styles.rest}>
            {STEPS.slice(1).map((s) => (
              <li key={s.title}>
                <b>{s.title}.</b> {s.body}
              </li>
            ))}
          </ol>
        )}
      </div>

      <div className={styles.bottom}>
        <button type="button" className={styles.quiet} aria-disabled={step === 0 || undefined} onClick={() => step > 0 && setStep(step - 1)}>
          Back
        </button>
        <span className={styles.dots} aria-hidden="true">
          {STEPS.map((s, i) => (
            <i key={s.title} data-on={i === step || undefined} />
          ))}
        </span>
        <button type="button" className={styles.next} onClick={() => (last ? onDone() : setStep(step + 1))}>
          {last ? "I’m OK for now" : "Next"}
        </button>
      </div>
    </div>
  );
}

// ---- in for 4, hold for 2, out for 6 ------------------------------------------------------

const PHASES = [
  { name: "Breathe in", seconds: 4 },
  { name: "Hold", seconds: 2 },
  { name: "Breathe out", seconds: 6 },
] as const;
const CYCLE = 12;

function phaseAt(tick: number) {
  let t = tick % CYCLE;
  for (const p of PHASES) {
    if (t < p.seconds) return { name: p.name, count: t + 1 };
    t -= p.seconds;
  }
  return { name: PHASES[0].name, count: 1 };
}

/** A circle that grows and shrinks with the breath; words and numbers alone where nothing may move. */
function Breathing() {
  const { appearance, palette, reducedMotion } = useAppearance();
  const still = skinAttributes(appearance, palette, reducedMotion)["data-motion"] === "Still";
  const [running, setRunning] = useState(false);
  const [tick, setTick] = useState(0);
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => {
    if (!running) return;
    timer.current = window.setInterval(() => setTick((t) => t + 1), 1000);
    return () => window.clearInterval(timer.current);
  }, [running]);
  const phase = phaseAt(tick);
  return (
    <button
      type="button"
      className={styles.breath}
      data-run={(running && !still) || undefined}
      aria-label={running ? "Stop the breathing guide" : "Start the breathing guide"}
      onClick={() => {
        setTick(0);
        setRunning(!running);
      }}
    >
      <span className={styles.circle} aria-hidden="true" />
      <span className={styles.breathWords} aria-hidden="true">
        {running ? (
          <>
            <b>{phase.name}</b>
            <span>{phase.count}</span>
          </>
        ) : (
          <b>Breathe with me</b>
        )}
      </span>
    </button>
  );
}
