"use client";
// Three short topics: the day on every device, the keyboard, privacy.
import Link from "next/link";
import { hostOf } from "@/lib/api";
import { dayStore } from "@/lib/neuropal/day";
import { syncStatus } from "@/lib/neuropal/dayModel";
import { setDaySyncEnabled, useDaySyncBusy } from "@/lib/neuropal/daySync";
import { setPrefs, usePrefs } from "@/lib/neuropal/prefs";
import { useAppSession } from "@/lib/neuropal/session";
import { useStored } from "@/lib/store";
import { announce } from "../common/announce";
import { SHORTCUTS_EVENT } from "../common/appNav";
import { useNow } from "../common/useNow";
import { SwitchRow } from "./SwitchRow";
import styles from "./settings.module.css";

/**
 * "Keep my day in sync" and the one line under it: the only place a problem
 * with it is ever shown (docs/DAY-SYNC.md §8). Not a live region: a sync
 * every few minutes must not talk over anything.
 */
export function DayTopic() {
  const { enabled, last, syncedAt } = useStored(dayStore).sync;
  const syncing = useDaySyncBusy();
  const now = new Date(useNow(30_000));
  return (
    <SwitchRow
      label="Keep my day in sync"
      help={
        <>
          Check-ins, anchors, the minimum day and the brain dump are on your server too, so that your other devices have them. They never go to an AI
          from there. <span className={styles.syncLine}>{syncStatus({ enabled, syncing, last, syncedAt, now }).text}</span>
        </>
      }
      checked={enabled}
      onChange={(on) => {
        if (setDaySyncEnabled(on)) announce(on ? "Your day will sync with your server." : "Off. Your day stays in this browser.");
      }}
    />
  );
}

export function KeyboardTopic() {
  const { shortcuts } = usePrefs();
  return (
    <>
      <SwitchRow label="Keyboard shortcuts" help="Single keys, like Space to read aloud or C for the calming steps. Never while you type." checked={shortcuts} onChange={(v) => setPrefs({ shortcuts: v })} />
      <div className={styles.row}>
        <button type="button" className="np-btn np-btn--ghost" onClick={() => window.dispatchEvent(new Event(SHORTCUTS_EVENT))}>
          Show all of them
        </button>
      </div>
    </>
  );
}

export function PrivacyTopic() {
  const { base } = useAppSession();
  return (
    <>
      <div>
        <h3>In this browser</h3>
        <ul className={styles.list}>
          <li>Your day, the chat with Pal, and, if you stay signed in, the documents you opened last.</li>
          <li>Signing out clears all of that.</li>
        </ul>
      </div>
      <div>
        <h3>On your server, {hostOf(base)}</h3>
        <ul className={styles.list}>
          <li>Your documents, where you are in them, your highlights and notes.</li>
          <li>Your look, and your day while it is kept in sync.</li>
          <li>What you ask about a document, and the chat with Pal until you clear it. The AI service your server uses answers them.</li>
        </ul>
      </div>
      <p>Nothing is sold, and there are no ads. NeuroPal is not a medical device and doesn’t replace care from a professional.</p>
      <div className={styles.row}>
        <Link href="/privacy/" className="np-btn np-btn--ghost">
          More about privacy
        </Link>
      </div>
    </>
  );
}
