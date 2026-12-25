"use client";
// "Brain dump": out of the head, sorted later or never. Anything can move to
// today's minimum day (a line longer than a task takes stays here too,
// whole); deleting has Undo.
import { useEffect, useId, useRef, useState } from "react";
import { addDump, moveDumpToDay, removeDump, restoreDump, type DumpItem } from "@/lib/neuropal/day";
import { palSay, type PalLook } from "@/lib/neuropal/look";
import { announce } from "../common/announce";
import { ListCheckIcon, TrashIcon } from "../common/icons";
import styles from "./pal.module.css";

export function DumpPanel({ pal, items }: { pal: PalLook; items: DumpItem[] }) {
  const id = useId();
  const [draft, setDraft] = useState("");
  const [said, setSaid] = useState<{ text: string; gone?: DumpItem } | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const undo = useRef<HTMLButtonElement>(null);

  // What was pressed went away with its line: the focus moves on.
  useEffect(() => {
    if (!said) return;
    (undo.current ?? input.current)?.focus();
    const t = window.setTimeout(() => setSaid(null), 6000);
    return () => window.clearTimeout(t);
  }, [said]);

  return (
    <>
      <form
        className={styles.field}
        onSubmit={(e) => {
          e.preventDefault();
          if (!addDump(draft)) return;
          setDraft("");
          announce("Saved.");
        }}
      >
        <label htmlFor={`${id}-new`} className="np-field-label">
          {palSay(pal, "dump")}
        </label>
        <div>
          <input ref={input} id={`${id}-new`} className="np-input" type="text" maxLength={2000} autoComplete="off" placeholder="A thought, a worry, a to-do" value={draft} onChange={(e) => setDraft(e.target.value)} />
          <button type="submit" className="np-btn" aria-disabled={!draft.trim() || undefined}>
            Save
          </button>
        </div>
      </form>
      {said ? (
        <p className={styles.said} role="status">
          <span>{said.text}</span>
          {said.gone ? (
            <button
              ref={undo}
              type="button"
              className="np-btn np-btn--quiet np-btn--small"
              onClick={() => {
                if (said.gone) restoreDump(said.gone);
                setSaid(null);
                input.current?.focus();
              }}
            >
              Undo
            </button>
          ) : null}
        </p>
      ) : null}
      {items.length ? (
        <ul className={styles.list} aria-label="Your brain dump">
          {items.map((d) => (
            <li key={d.id}>
              <p className={styles.thought}>{d.text}</p>
              <button
                type="button"
                className="np-icon-btn"
                aria-label={`Move to your minimum day: ${d.text}`}
                title="Move to your minimum day"
                onClick={() => {
                  const moved = moveDumpToDay(d);
                  if (moved) setSaid({ text: `“${moved.title}” is on your minimum day.${moved.kept ? " The whole note stays here." : ""}` });
                }}
              >
                <ListCheckIcon />
              </button>
              <button
                type="button"
                className="np-icon-btn"
                aria-label={`Delete: ${d.text}`}
                title="Delete"
                onClick={() => {
                  const gone = removeDump(d.id);
                  if (gone) setSaid({ text: "Deleted.", gone });
                }}
              >
                <TrashIcon />
              </button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="np-muted">{palSay(pal, "dumpEmpty")}</p>
      )}
    </>
  );
}
