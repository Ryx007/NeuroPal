"use client";
// The minimum day: a few small things that make today count. The ticks are
// for today only. Edit adds and takes away, with Undo.
import { useEffect, useId, useRef, useState } from "react";
import { addTask, removeTask, restoreTask, toggleTask, type DayTask } from "@/lib/neuropal/day";
import type { TileSize } from "@/lib/neuropal/look";
import { announce } from "../common/announce";
import { CheckIcon, TrashIcon } from "../common/icons";
import styles from "./home.module.css";

const FIRST = 3;

/** `draft`: what is typed into the new line, or null while nothing is edited. */
export function MinimumDay({ size, tasks, draft, onDraft }: { size: TileSize; tasks: DayTask[]; draft: string | null; onDraft: (d: string | null) => void }) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [gone, setGone] = useState<{ task: DayTask; index: number } | null>(null);
  const undo = useRef<HTMLButtonElement>(null);
  const editing = draft !== null;
  const done = tasks.filter((t) => t.done).length;
  const all = open || editing || size === "L";
  const shown = all ? tasks : size === "S" ? [] : tasks.slice(0, FIRST);
  const hidden = tasks.length - shown.length;

  // What was pressed went away with its row: the focus moves on to Undo.
  useEffect(() => {
    if (!gone) return;
    undo.current?.focus();
    const t = window.setTimeout(() => setGone(null), 6000);
    return () => window.clearTimeout(t);
  }, [gone]);

  return (
    <section aria-labelledby={id}>
      <div className={styles.head}>
        <h2 id={id} className="np-heading">
          Minimum day
        </h2>
        {tasks.length ? (
          <p className="np-muted">
            {done} of {tasks.length} done
          </p>
        ) : null}
        <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={() => onDraft(editing ? null : "")}>
          {editing ? "Finish" : "Edit"}
          <span className="np-sr-only"> the minimum day</span>
        </button>
      </div>
      {shown.length ? (
        <ul className={styles.tasks}>
          {shown.map((t) => (
            <li key={t.id}>
              <label className={styles.task}>
                <input type="checkbox" className="np-sr-only" checked={t.done} onChange={() => toggleTask(t.id)} />
                <span className={styles.tick} aria-hidden="true">
                  {t.done ? <CheckIcon /> : null}
                </span>
                <span className={styles.taskText}>
                  <span>{t.title}</span>
                  {t.subtitle ? <span className="np-muted">{t.subtitle}</span> : null}
                </span>
              </label>
              {editing ? (
                <button type="button" className="np-icon-btn" aria-label={`Remove ${t.title}`} onClick={() => setGone(removeTask(t.id))}>
                  <TrashIcon />
                </button>
              ) : null}
            </li>
          ))}
        </ul>
      ) : null}
      {gone ? (
        <p className={styles.undo} role="status">
          <span>Removed “{gone.task.title}”.</span>
          <button
            ref={undo}
            type="button"
            className="np-btn np-btn--quiet np-btn--small"
            onClick={() => {
              restoreTask(gone.task, gone.index);
              setGone(null);
            }}
          >
            Undo
          </button>
        </p>
      ) : null}
      {editing ? (
        <form
          className={styles.add}
          onSubmit={(e) => {
            e.preventDefault();
            if (!addTask(draft)) return;
            announce(`Added “${draft.trim()}”.`);
            onDraft("");
          }}
        >
          <label htmlFor={`${id}-new`} className="np-field-label">
            One small thing for today
          </label>
          <div>
            <input id={`${id}-new`} className="np-input" type="text" maxLength={120} autoComplete="off" autoFocus value={draft} onChange={(e) => onDraft(e.target.value)} />
            <button type="submit" className="np-btn np-btn--ghost" aria-disabled={!draft.trim() || undefined}>
              Add
            </button>
          </div>
        </form>
      ) : !tasks.length ? (
        <p className="np-muted">Nothing on it yet. Edit adds one small thing.</p>
      ) : null}
      {hidden > 0 || (open && size !== "L" && !editing) ? (
        <button type="button" className="np-btn np-btn--quiet np-btn--small" aria-expanded={open} onClick={() => setOpen(!open)}>
          {open ? "Show fewer" : size === "S" ? "Show" : `${hidden} more`}
        </button>
      ) : null}
    </section>
  );
}
