"use client";
// "Break it down": a big task in, three to seven small steps out, from the
// server's AI (POST /api/pal/breakdown). Without it (no connection, busy, an
// answer that doesn't work) Pal's own steps take over, and the panel says so.
// Any step can go on today's minimum day; the first can start with a sit.
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "@/lib/neuropal/client";
import { addTask } from "@/lib/neuropal/day";
import { palSay, type PalLook } from "@/lib/neuropal/look";
import { palBreakdown } from "@/lib/neuropal/pal";
import { cleanSteps, CRISIS_REPLY, localBreakdown, looksLikeCrisis, OFFLINE_STEPS_NOTE, TASK_MAX_CHARS, type OfflineReason } from "@/lib/neuropal/palLogic";
import { startSit } from "@/lib/neuropal/palState";
import { announce } from "../common/announce";
import { CalmLine } from "../common/HelpLines";
import { CheckIcon, PlusIcon } from "../common/icons";
import styles from "./pal.module.css";

const SLOW_MS = 6000;

interface Result {
  steps: string[];
  offline: OfflineReason | null;
}

const reasonFor = (e: unknown): OfflineReason => (e instanceof ApiError && e.status === 0 ? "offline" : e instanceof ApiError && e.status === 429 ? "limited" : "error");

export function BreakdownPanel({ pal, onSit }: { pal: PalLook; onSit: () => void }) {
  const id = useId();
  const [task, setTask] = useState("");
  const [busy, setBusy] = useState<"yes" | "slow" | null>(null);
  const [result, setResult] = useState<Result | null>(null);
  const [ticked, setTicked] = useState<Record<number, boolean>>({});
  const [added, setAdded] = useState<Record<number, boolean>>({});
  const [missing, setMissing] = useState(false);
  // A task that sounds like a crisis never becomes steps (and is never sent).
  const [crisis, setCrisis] = useState<string | null>(null);
  const asking = useRef<AbortController | null>(null);
  const slow = useRef(0);

  useEffect(
    () => () => {
      asking.current?.abort();
      window.clearTimeout(slow.current);
    },
    [],
  );

  const show = (r: Result | null, crisisReply: string | null = null) => {
    asking.current?.abort();
    asking.current = null;
    window.clearTimeout(slow.current);
    setBusy(null);
    setCrisis(crisisReply);
    setResult(r);
    setTicked({});
    setAdded({});
    announce(crisisReply ?? `${r?.steps.length ?? 0} small steps.${r?.offline ? ` ${OFFLINE_STEPS_NOTE[r.offline]}` : ""}`);
  };

  const run = async (e: FormEvent) => {
    e.preventDefault();
    const t = task.trim();
    setMissing(!t);
    if (!t || busy) return;
    if (looksLikeCrisis(t)) return show(null, CRISIS_REPLY);
    const ctrl = new AbortController();
    asking.current = ctrl;
    setBusy("yes");
    setResult(null);
    setCrisis(null);
    announce("Making the steps…");
    slow.current = window.setTimeout(() => {
      setBusy("slow");
      announce("Still thinking. Quick steps are ready if you’d rather not wait.");
    }, SLOW_MS);
    try {
      const r = await palBreakdown(t, ctrl.signal);
      if (asking.current !== ctrl) return;
      if (r?.crisis) return show(null, r.reply?.trim() || CRISIS_REPLY);
      const steps = cleanSteps(r?.steps);
      show(steps ? { steps, offline: null } : { steps: localBreakdown(t), offline: "error" });
    } catch (err) {
      if (asking.current === ctrl) show({ steps: localBreakdown(t), offline: reasonFor(err) });
    }
  };

  return (
    <>
      <form className={styles.field} onSubmit={run} noValidate>
        <label htmlFor={`${id}-task`} className="np-field-label">
          {palSay(pal, "breakdown")}
        </label>
        <div>
          <input
            id={`${id}-task`}
            className="np-input"
            type="text"
            maxLength={TASK_MAX_CHARS}
            autoComplete="off"
            placeholder="Write the intro of my thesis"
            value={task}
            aria-invalid={missing || undefined}
            aria-describedby={missing ? `${id}-missing` : undefined}
            onChange={(e) => {
              setTask(e.target.value);
              setMissing(false);
            }}
          />
          <button type="submit" className="np-btn" aria-disabled={busy !== null || undefined}>
            Make steps
          </button>
        </div>
        {missing ? (
          <p id={`${id}-missing`} className={styles.problem} role="alert">
            Type the task first. Anything goes, big or small.
          </p>
        ) : null}
      </form>

      {busy ? (
        <div className={styles.waiting}>
          <p>{busy === "slow" ? "Still thinking." : "Making the steps…"}</p>
          {busy === "slow" ? (
            <button type="button" className="np-btn np-btn--ghost" onClick={() => show({ steps: localBreakdown(task), offline: "quick" })}>
              Use quick steps now
            </button>
          ) : null}
        </div>
      ) : null}

      {crisis ? (
        <div className={styles.crisis}>
          <p>{crisis}</p>
          <CalmLine />
        </div>
      ) : null}

      {result ? (
        <section aria-label="The steps" className={styles.result}>
          <ol className={styles.list}>
            {result.steps.map((step, i) => (
              <li key={`${i}-${step}`}>
                <label className={styles.step}>
                  <input type="checkbox" className="np-sr-only" checked={Boolean(ticked[i])} onChange={(e) => setTicked((m) => ({ ...m, [i]: e.target.checked }))} />
                  <span className={styles.stepBox} aria-hidden="true">
                    {ticked[i] ? <CheckIcon /> : i + 1}
                  </span>
                  <span>{step}</span>
                </label>
                <button
                  type="button"
                  className="np-icon-btn"
                  aria-disabled={added[i] || undefined}
                  aria-label={added[i] ? "On your minimum day" : `Add to your minimum day: ${step}`}
                  title={added[i] ? "On your minimum day" : "Add to your minimum day"}
                  onClick={() => {
                    if (added[i] || !addTask(step)) return;
                    setAdded((m) => ({ ...m, [i]: true }));
                    announce("Added to your minimum day.");
                  }}
                >
                  {added[i] ? <CheckIcon /> : <PlusIcon />}
                </button>
              </li>
            ))}
          </ol>
          {result.offline ? <p className="np-help">{OFFLINE_STEPS_NOTE[result.offline]}</p> : null}
          <button
            type="button"
            className="np-btn np-btn--ghost"
            onClick={() => {
              startSit({ minutes: 10, label: result.steps[0] });
              announce(palSay(pal, "sitStart"));
              onSit();
            }}
          >
            Do step 1 with me<span className="np-sr-only">, for 10 minutes</span>
          </button>
        </section>
      ) : null}
    </>
  );
}
