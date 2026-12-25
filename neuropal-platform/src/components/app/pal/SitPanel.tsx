"use client";
// "Sit with me": company while someone works. 10, 25 or 45 minutes; Pal stays
// on the screen with the minutes that are left (no ticking seconds), asks
// once at halfway, and at the end offers to note what was done. The shell
// watches the clock on every page.
import { useEffect, useId, useRef, useState, type RefObject } from "react";
import { toggleTask, type DayTask } from "@/lib/neuropal/day";
import { palSay, type PalLook, type PalMood } from "@/lib/neuropal/look";
import { leftLabel, SIT_LENGTHS } from "@/lib/neuropal/palLogic";
import { answerSitCheck, clearSit, endSit, saveSitNote, startSit, useSit, type PalSit } from "@/lib/neuropal/palState";
import { announce } from "../common/announce";
import { PalAvatar } from "../common/PalAvatar";
import { useNow } from "../common/useNow";
import styles from "./pal.module.css";

type HeadRef = RefObject<HTMLHeadingElement | null>;

export function SitPanel({ pal, tasks, mood }: { pal: PalLook; tasks: DayTask[]; mood: PalMood }) {
  const { sit, notes } = useSit();
  const phase = !sit ? "pick" : sit.endedAt ? "ended" : "running";
  const head = useRef<HTMLHeadingElement>(null);
  const was = useRef(phase);

  // The pressed button goes away with its phase: the focus moves to the
  // heading of what comes (only if it was in here).
  useEffect(() => {
    if (was.current === phase) return;
    was.current = phase;
    const panel = head.current?.closest("[role=tabpanel]");
    const now = document.activeElement;
    if (panel && (!now || now === document.body || panel.contains(now))) head.current?.focus();
  }, [phase]);

  if (sit?.endedAt) return <Ended pal={pal} sit={sit} tasks={tasks} head={head} />;
  if (sit) return <Running pal={pal} sit={sit} mood={mood} head={head} />;
  return <Pick pal={pal} last={notes[0]} head={head} />;
}

function Pick({ pal, last, head }: { pal: PalLook; last?: { minutes: number; note: string }; head: HeadRef }) {
  const id = useId();
  const [label, setLabel] = useState("");
  return (
    <>
      <h2 ref={head} tabIndex={-1} className="np-heading">
        {palSay(pal, "sit")}
      </h2>
      <div className={styles.narrow}>
        <label htmlFor={`${id}-label`} className="np-field-label">
          What are you working on, if you like
        </label>
        <input id={`${id}-label`} className="np-input" type="text" maxLength={120} autoComplete="off" value={label} onChange={(e) => setLabel(e.target.value)} />
      </div>
      <div className={styles.lengths} role="group" aria-label="How long">
        {SIT_LENGTHS.map((m) => (
          <button
            key={m}
            type="button"
            className="np-btn np-btn--ghost"
            onClick={() => {
              startSit({ minutes: m, label });
              announce(palSay(pal, "sitStart"));
            }}
          >
            {m} minutes
          </button>
        ))}
      </div>
      {last ? (
        <p className="np-muted">
          Last time: {last.minutes} minutes{last.note ? `. ${last.note}` : ""}
        </p>
      ) : null}
    </>
  );
}

function Running({ pal, sit, mood, head }: { pal: PalLook; sit: PalSit; mood: PalMood; head: HeadRef }) {
  const now = useNow(5000);
  const [notReally, setNotReally] = useState(false);
  const done = Math.round(100 * Math.min(1, Math.max(0, (now - sit.startedAt) / Math.max(1, sit.endsAt - sit.startedAt))));
  return (
    <div className={styles.running}>
      <PalAvatar pal={pal} size={136} mood={mood} />
      <h2 ref={head} tabIndex={-1} className="np-title">
        {leftLabel(sit.endsAt, now)}
      </h2>
      {sit.label ? <p>{sit.label}</p> : null}
      <progress className={styles.progress} max={100} value={done} aria-label="How much of the time has passed" />
      {sit.checkIn === "asked" ? (
        <>
          <p role="status">{notReally ? "That’s okay. Stop here, or keep going?" : palSay(pal, "sitCheck")}</p>
          <div className={styles.actions}>
            {notReally ? (
              <button type="button" className="np-btn np-btn--ghost" onClick={() => answerSitCheck("no")}>
                Keep going
              </button>
            ) : (
              <>
                <button type="button" className="np-btn np-btn--ghost" onClick={() => answerSitCheck("yes")}>
                  Still with it
                </button>
                <button type="button" className="np-btn np-btn--ghost" onClick={() => setNotReally(true)}>
                  Not really
                </button>
              </>
            )}
          </div>
        </>
      ) : null}
      <button type="button" className="np-btn" onClick={() => endSit()}>
        Stop here
      </button>
    </div>
  );
}

function Ended({ pal, sit, tasks, head }: { pal: PalLook; sit: PalSit; tasks: DayTask[]; head: HeadRef }) {
  const id = useId();
  const [note, setNote] = useState("");
  const task = tasks.find((t) => t.id === sit.taskId);
  const minutes = sit.endReason === "time" ? sit.minutes : Math.max(1, Math.round(((sit.endedAt || sit.endsAt) - sit.startedAt) / 60000));
  const spent = `${minutes} ${minutes === 1 ? "minute" : "minutes"}`;
  return (
    <form
      className={styles.ended}
      onSubmit={(e) => {
        e.preventDefault();
        if (!note.trim()) return;
        saveSitNote(note);
        announce("Saved.");
      }}
    >
      <h2 ref={head} tabIndex={-1} className="np-heading">
        {sit.endReason === "time" ? `That was ${spent}${sit.label ? ` on ${sit.label}` : ""}.` : `You stopped after ${spent}. That counts.`}
      </h2>
      {task ? (
        <button type="button" className="np-btn np-btn--ghost" aria-pressed={task.done} onClick={() => toggleTask(task.id)}>
          {task.done ? `“${task.title}” is ticked off` : `Tick off “${task.title}”`}
        </button>
      ) : null}
      <div className={styles.narrow}>
        <label htmlFor={`${id}-note`} className="np-field-label">
          {palSay(pal, "sitEnd")}
        </label>
        <textarea id={`${id}-note`} className="np-input" rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />
      </div>
      <div className={styles.actions}>
        <button type="submit" className="np-btn" aria-disabled={!note.trim() || undefined}>
          Save the note
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={() => clearSit()}>
          Not now
        </button>
      </div>
    </form>
  );
}
