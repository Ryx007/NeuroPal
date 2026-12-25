"use client";
// All anchors of the day: a tick for today, and a press on one to change it.
// Adding and changing happen in place of the list. Deleting has Undo.
// Closing with something typed asks first.
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { addAnchor, ANCHOR_CATEGORIES, DEFAULT_FLEX, FLEX_CHOICES, hhmm, removeAnchor, restoreAnchor, setAnchorStatus, updateAnchor, type Anchor, type AnchorCategory } from "@/lib/neuropal/day";
import { ChoiceChips } from "../common/bits";
import { Dialog } from "../common/Dialog";
import { CheckIcon, PlusIcon, TrashIcon } from "../common/icons";
import { CategoryIcon } from "./anchorBits";
import styles from "./home.module.css";

export type AnchorsTarget = { edit: string } | { add: true } | null;

interface Draft {
  title: string;
  subtitle: string;
  time: string;
  flex: number;
  category: AnchorCategory;
}

function draftFor(a: Anchor | null, now: Date): Draft {
  if (a) return { title: a.title, subtitle: a.subtitle, time: hhmm(a.time), flex: a.flexMinutes, category: a.category };
  return { title: "", subtitle: "", time: hhmm({ hour: (now.getHours() + 1) % 24, minute: 0 }), flex: DEFAULT_FLEX, category: "other" };
}

const flexWords = (m: number) => (m === 0 ? "Exactly then" : m === 60 ? "An hour before or after" : `${m} minutes before or after`);

export function AnchorsDialog({ open, onClose, target, anchors, now }: { open: boolean; onClose: () => void; target: AnchorsTarget; anchors: Anchor[]; now: Date }) {
  const id = useId();
  const typed = useRef(false);
  const [asking, setAsking] = useState(false);
  const close = () => {
    typed.current = false;
    setAsking(false);
    onClose();
  };
  return (
    <Dialog open={open} onClose={() => (typed.current ? setAsking(true) : close())} title="Anchors" labelledBy={`${id}-title`}>
      <Anchors
        target={target}
        anchors={anchors}
        now={now}
        asking={asking}
        onTyped={(yes) => {
          typed.current = yes;
          if (!yes) setAsking(false);
        }}
        onDiscard={close}
      />
    </Dialog>
  );
}

interface Inside {
  target: AnchorsTarget;
  anchors: Anchor[];
  now: Date;
  /** Someone wanted to close it with something typed. */
  asking: boolean;
  onTyped: (yes: boolean) => void;
  onDiscard: () => void;
}

function Anchors({ target, anchors, now, asking, onTyped, onDiscard }: Inside) {
  const id = useId();
  const first = target && "edit" in target ? target.edit : target ? "new" : null;
  const [editing, setEditing] = useState<string | null>(first);
  const [gone, setGone] = useState<Anchor | null>(null);
  const focusNext = useRef<string | null>(null);

  // The list and the form take each other's place: the focus goes along.
  useEffect(() => {
    const to = focusNext.current;
    if (!to) return;
    focusNext.current = null;
    (document.getElementById(to) ?? document.getElementById(`${id}-add`))?.focus();
  });
  useEffect(() => {
    if (!gone) return;
    const t = window.setTimeout(() => setGone(null), 6000);
    return () => window.clearTimeout(t);
  }, [gone]);

  const back = (to: string | null) => {
    onTyped(false);
    setEditing(null);
    focusNext.current = to ? `${id}-${to}` : `${id}-add`;
  };

  if (editing) {
    const anchor = anchors.find((a) => a.id === editing) ?? null;
    return (
      <AnchorForm
        key={editing}
        anchor={anchor}
        now={now}
        asking={asking}
        onTyped={onTyped}
        onDiscard={onDiscard}
        onDone={(saved) => back(saved)}
        onDelete={() => {
          setGone(anchor ? removeAnchor(anchor.id) : null);
          back("undo");
        }}
      />
    );
  }
  return (
    <>
      {anchors.length ? (
        <ul className={styles.anchorList}>
          {anchors.map((a) => {
            const done = a.status === "done";
            return (
              <li key={a.id}>
                <button id={`${id}-${a.id}`} type="button" className={styles.anchorRow} onClick={() => setEditing(a.id)}>
                  <CategoryIcon category={a.category} />
                  <span className={styles.rowText}>
                    <b>{a.title}</b>
                    <span className="np-muted">
                      {hhmm(a.time)}
                      {done ? ", done today" : ""}
                    </span>
                  </span>
                </button>
                <button type="button" className={styles.tickButton} aria-pressed={done} aria-label={`${a.title}: done today`} onClick={() => setAnchorStatus(a.id, done ? "upcoming" : "done")}>
                  <span className={styles.tick}>{done ? <CheckIcon /> : null}</span>
                </button>
              </li>
            );
          })}
        </ul>
      ) : (
        <p>An anchor is a fixed point in your day, like meds, a break or a study block.</p>
      )}
      {gone ? (
        <p className={styles.undo} role="status">
          <span>Deleted “{gone.title}”.</span>
          <button
            id={`${id}-undo`}
            type="button"
            className="np-btn np-btn--quiet np-btn--small"
            onClick={() => {
              restoreAnchor(gone);
              setGone(null);
              focusNext.current = `${id}-${gone.id}`;
            }}
          >
            Undo
          </button>
        </p>
      ) : null}
      <button id={`${id}-add`} type="button" className="np-btn" data-autofocus onClick={() => setEditing("new")}>
        <PlusIcon />
        Add an anchor
      </button>
    </>
  );
}

function AnchorForm({
  anchor,
  now,
  asking,
  onTyped,
  onDiscard,
  onDone,
  onDelete,
}: Pick<Inside, "now" | "asking" | "onTyped" | "onDiscard"> & { anchor: Anchor | null; onDone: (saved: string | null) => void; onDelete: () => void }) {
  const id = useId();
  const [draft, setDraft] = useState<Draft>(() => draftFor(anchor, now));
  const [problem, setProblem] = useState<"title" | "time" | null>(null);
  const name = useRef<HTMLInputElement>(null);
  useEffect(() => {
    name.current?.focus();
  }, []);

  const change = (patch: Partial<Draft>) => {
    setDraft((d) => ({ ...d, ...patch }));
    setProblem(null);
    onTyped(true);
  };
  const save = (e: FormEvent) => {
    e.preventDefault();
    const title = draft.title.trim();
    const time = /^(\d{1,2}):(\d{2})/.exec(draft.time);
    if (!title || !time) {
      setProblem(title ? "time" : "title");
      if (!title) name.current?.focus();
      return;
    }
    const input = { title, subtitle: draft.subtitle.trim(), hour: Number(time[1]), minute: Number(time[2]), flexMinutes: draft.flex, category: draft.category };
    if (anchor) updateAnchor(anchor.id, input);
    onDone(anchor ? anchor.id : addAnchor(input));
  };

  return (
    <form className={styles.anchorForm} onSubmit={save} noValidate>
      <div>
        <label htmlFor={`${id}-name`} className="np-field-label">
          Name
        </label>
        <input ref={name} id={`${id}-name`} className="np-input" type="text" maxLength={120} placeholder="Evening meds" value={draft.title} aria-invalid={problem === "title" || undefined} aria-describedby={problem === "title" ? `${id}-problem` : undefined} onChange={(e) => change({ title: e.target.value })} />
        {problem === "title" ? (
          <p id={`${id}-problem`} className={styles.problem} role="alert">
            Give it a name.
          </p>
        ) : null}
      </div>
      <div className={styles.pair}>
        <div>
          <label htmlFor={`${id}-time`} className="np-field-label">
            Time
          </label>
          <input id={`${id}-time`} className="np-input" type="time" step={60} value={draft.time} aria-invalid={problem === "time" || undefined} aria-describedby={problem === "time" ? `${id}-problem` : undefined} onChange={(e) => change({ time: e.target.value })} />
          {problem === "time" ? (
            <p id={`${id}-problem`} className={styles.problem} role="alert">
              Pick a time.
            </p>
          ) : null}
        </div>
        <div>
          <label htmlFor={`${id}-flex`} className="np-field-label">
            What counts
          </label>
          <select id={`${id}-flex`} className="np-input" value={draft.flex} onChange={(e) => change({ flex: Number(e.target.value) })}>
            {FLEX_CHOICES.map((m) => (
              <option key={m} value={m}>
                {flexWords(m)}
              </option>
            ))}
          </select>
        </div>
      </div>
      <ChoiceChips label="Kind" value={draft.category} choices={ANCHOR_CATEGORIES.map((c) => ({ value: c.id, label: c.label }))} onChange={(category) => change({ category })} />
      <div>
        <label htmlFor={`${id}-details`} className="np-field-label">
          Details, if you like
        </label>
        <input id={`${id}-details`} className="np-input" type="text" maxLength={200} placeholder="With water" value={draft.subtitle} onChange={(e) => change({ subtitle: e.target.value })} />
      </div>
      {asking ? (
        <p role="alert" className={styles.asking}>
          This isn’t saved yet.
          <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={onDiscard}>
            Close without saving
          </button>
        </p>
      ) : null}
      <div className={styles.actions}>
        <button type="submit" className="np-btn">
          Save
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={() => onDone(anchor?.id ?? null)}>
          Cancel
        </button>
        {anchor ? (
          <button type="button" className={`np-btn np-btn--quiet ${styles.pushRight}`} onClick={onDelete}>
            <TrashIcon />
            Delete
          </button>
        ) : null}
      </div>
    </form>
  );
}
