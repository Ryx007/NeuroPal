"use client";
// The "?" list: every key, and the switch that turns the single letters off.
import { useId } from "react";
import { setPrefs, usePrefs } from "@/lib/neuropal/prefs";
import { Kbd, Switch } from "./bits";
import { Dialog } from "./Dialog";
import styles from "../shell.module.css";

// Each row: one or more chords ("Shift + ↑"), joined by "then" or "or".
type Row = { chords: string[][]; join?: "then" | "or"; what: string };

const GROUPS: { title: string; rows: Row[] }[] = [
  {
    title: "Anywhere",
    rows: [
      { chords: [["C"]], what: "Calming steps" },
      { chords: [["G"], ["H"]], join: "then", what: "Home" },
      { chords: [["G"], ["L"]], join: "then", what: "Library" },
      { chords: [["G"], ["P"]], join: "then", what: "Pal" },
      { chords: [["G"], ["S"]], join: "then", what: "Settings" },
      { chords: [["?"]], what: "This list" },
      { chords: [["Esc"]], what: "Close what is open" },
    ],
  },
  {
    title: "Reading",
    rows: [
      { chords: [["←"], ["→"]], join: "or", what: "Turn the page" },
      { chords: [["Home"], ["End"]], join: "or", what: "First or last page" },
      { chords: [["Space"]], what: "Listen or pause" },
      { chords: [["Shift", "←"], ["Shift", "→"]], join: "or", what: "Back or forward a sentence" },
      { chords: [["Shift", "↑"], ["Shift", "↓"]], join: "or", what: "Back or forward a paragraph" },
      { chords: [["B"]], what: "Bookmark" },
      { chords: [["/"]], what: "Search in the document" },
      { chords: [["T"]], what: "Contents" },
      { chords: [["D"]], what: "Display options" },
      { chords: [["S"]], what: "Study" },
      { chords: [["F"]], what: "Hide or show the bars" },
      { chords: [["R"]], what: "Reading ruler; ↑ and ↓ move it" },
    ],
  },
];

const SPOKEN: Record<string, string> = { "←": "Left arrow", "→": "Right arrow", "↑": "Up arrow", "↓": "Down arrow", Esc: "Escape", "/": "Slash", "?": "Question mark" };

function Key({ k }: { k: string }) {
  const spoken = SPOKEN[k];
  return spoken ? (
    <Kbd>
      <span aria-hidden="true">{k}</span>
      <span className="np-sr-only">{spoken}</span>
    </Kbd>
  ) : (
    <Kbd>{k}</Kbd>
  );
}

export function ShortcutsDialog({ open, onClose }: { open: boolean; onClose: () => void }) {
  const id = useId();
  const prefs = usePrefs();
  return (
    <Dialog open={open} onClose={onClose} title="Keyboard" labelledBy={`${id}-title`}>
      <div className={styles.keysToggle}>
        <span id={`${id}-switch`}>
          Single keys
          <span className="np-help" style={{ display: "block" }}>
            Never while you type. Arrows and Escape always work.
          </span>
        </span>
        <Switch checked={prefs.shortcuts} labelledBy={`${id}-switch`} onChange={(shortcuts) => setPrefs({ shortcuts })} />
      </div>
      {GROUPS.map((g) => (
        <table key={g.title} className={styles.keysTable}>
          <caption>{g.title}</caption>
          <thead className="np-sr-only">
            <tr>
              <th scope="col">Keys</th>
              <th scope="col">What they do</th>
            </tr>
          </thead>
          <tbody>
            {g.rows.map((r) => (
              <tr key={r.what}>
                <td>
                  {r.chords.map((chord, i) => (
                    <span key={chord.join("+")} className={styles.chord}>
                      {i > 0 ? ` ${r.join ?? "then"} ` : null}
                      {chord.map((k, j) => (
                        <span key={k}>
                          {j > 0 ? " + " : null}
                          <Key k={k} />
                        </span>
                      ))}
                    </span>
                  ))}
                </td>
                <td>{r.what}</td>
              </tr>
            ))}
          </tbody>
        </table>
      ))}
    </Dialog>
  );
}
