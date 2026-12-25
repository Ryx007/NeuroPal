"use client";
// Sign out on this device. What the server hasn't heard of yet goes there
// first; when it can't, the person decides, because signing out clears it.
import { useId, useState, type ReactNode } from "react";
import { syncDayNow } from "@/lib/neuropal/daySync";
import { dayStore } from "@/lib/neuropal/day";
import { endSession } from "@/lib/neuropal/localData";
import { sendUnsent } from "@/lib/neuropal/reader/unsent";
import { Dialog } from "../common/Dialog";
import styles from "./settings.module.css";

const PATIENCE_MS = 6000;

/** Sends what waits; answers what would be lost by signing out now, in words. */
async function whatWouldGo(): Promise<string[]> {
  const late = new Promise<null>((r) => window.setTimeout(() => r(null), PATIENCE_MS));
  const [documents, day] = await Promise.all([Promise.race([sendUnsent(), late]), Promise.race([syncDayNow(), late])]);
  const lost: string[] = [];
  if (documents !== 0) lost.push(documents === 1 ? "Your place, highlights or notes in one document" : documents ? `Your places, highlights or notes in ${documents} documents` : "Places, highlights or notes in your documents");
  if (day !== true) lost.push(dayStore.get().sync.enabled ? "What you changed in your day" : "Your day: it is only in this browser, because “Keep my day in sync” is off");
  return lost;
}

export function SignOut({ children, className = "np-btn np-btn--ghost" }: { children: ReactNode; className?: string }) {
  const id = useId();
  const [busy, setBusy] = useState(false);
  const [lost, setLost] = useState<string[]>([]);
  const go = async () => {
    if (busy) return;
    setBusy(true);
    const would = await whatWouldGo().catch(() => []);
    setBusy(false);
    if (would.length) setLost(would);
    else endSession("signed-out");
  };
  return (
    <>
      <button type="button" className={className} onClick={() => void go()} aria-disabled={busy || undefined}>
        {busy ? "One moment…" : children}
      </button>
      <Dialog open={lost.length > 0} onClose={() => setLost([])} title="Sign out anyway?" labelledBy={`${id}-out`}>
        <p>This hasn’t reached your server, and signing out clears it from this browser:</p>
        <ul>
          {lost.map((l) => (
            <li key={l}>{l}</li>
          ))}
        </ul>
        <div className={styles.row}>
          <button type="button" className="np-btn" onClick={() => setLost([])} data-autofocus>
            Stay signed in
          </button>
          <button type="button" className="np-btn np-btn--quiet" onClick={() => endSession("signed-out")}>
            Sign out, clear it
          </button>
        </div>
      </Dialog>
    </>
  );
}
