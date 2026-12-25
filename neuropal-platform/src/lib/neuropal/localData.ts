// What this browser keeps for the signed-in account, and the one way a
// session ends.
//
// The account's own things (lib/keys.ts OWN, and in offline.ts the places and
// marks): today with its brain dump, the talk with Pal, "Sit with me", the
// flashcards. They are where the session is: on this device with "Keep me
// signed in", else in this tab only, and gone with it.
// Copies of what the server has: documents, covers, the library list; the
// upload queue, document tickets, answers and summaries (in memory).
//
//   Sign out, Delete account      everything goes, before the sign-in shows
//   another account signs in      everything of the one before goes first
//   the server ends the session   the copies go. The own things wait, unseen:
//   (it expired, the password     some may never have reached the server, and
//   changed elsewhere)            nobody chose to throw them away. The same
//                                 account finds them, another one clears them
//
// Kept through all of it — this device's preferences: reading voice, speed,
// fonts and shortcuts (prefs.ts), the server address, "Keep my day in sync"
// (day.ts), the skin and its colours (unclaimed, so the next account's own look
// wins over them).
//
// Modules with something in memory (uploads, tickets, the library, the look
// sync) drop it with `onForget`; what is stored is cleared here.
import { personalArea, saveSession, sessionStore } from "@/lib/api";
import { releaseLook } from "@/lib/appearanceStore";
import { OWN, WAITING_KEY } from "@/lib/keys";
import { readRaw, writeRaw } from "@/lib/store";
import { forgetDay } from "./day";
import { currentSession, ownerStore } from "./owner";
import { chatStore, sitStore } from "./palState";

/** Saved documents, places and marks (offline.ts), deleted here so that they go even where that was never loaded. */
export const OFFLINE_DB = "np-offline";

/** `ended`: the server ended the session, so what the account wrote here stays (offline.ts). */
type Forget = (ended: boolean) => number | void;
const forgetters = new Set<Forget>();

/** Run `fn` whenever this tab forgets an account's things. It may return how many unfinished uploads it stopped. */
export function onForget(fn: Forget): () => void {
  forgetters.add(fn);
  return () => {
    forgetters.delete(fn);
  };
}

/** Whose things this tab has in memory. */
let held: string | null = null;

function forgetTab(ended = false): number {
  held = null;
  let stopped = 0;
  for (const fn of [...forgetters]) {
    try {
      stopped += Number(fn(ended)) || 0;
    } catch {
      /* the rest must still go */
    }
  }
  return stopped;
}

// Signed out in another tab, or somebody else signed in there: what this tab
// still has in memory goes before it can show to them.
if (typeof window !== "undefined") {
  ownerStore.subscribe(() => {
    if (held !== null && ownerStore.get() !== held) forgetTab();
  });
}

/** Forget everything personal this browser holds. Returns how many unfinished uploads were stopped. */
export function forgetLocalData(): number {
  const stopped = forgetTab();
  // First of the stored ones: from here on nothing can write personal things.
  // (The day's sync hears of it and still sends what it hadn't.)
  ownerStore.clear();
  chatStore.clear();
  sitStore.clear();
  forgetDay();
  for (const key of Object.values(OWN)) {
    writeRaw("session", key, null);
    if (key !== OWN.day) writeRaw("local", key, null); // (forgetDay leaves the switch there)
  }
  writeRaw("session", WAITING_KEY, null);
  deleteOffline();
  releaseLook();
  return stopped;
}

function deleteOffline() {
  try {
    indexedDB.deleteDatabase(OFFLINE_DB);
  } catch {
    /* no database here */
  }
}

/** The own things from this device into this tab, or back. */
function moveOwn(from: "local" | "session", to: "local" | "session") {
  for (const key of Object.values(OWN)) {
    const raw = readRaw(from, key);
    if (raw === null) continue;
    writeRaw(to, key, raw);
    writeRaw(from, key, null);
  }
}

/**
 * A session started in this tab (a sign-in, or a load with one): this
 * browser's personal things become `account`'s. Another account's go first,
 * before anything of them can show. Things without an owner (from before there
 * were any) are kept for whoever signs in.
 */
export function claimLocalData(account: string) {
  if (held !== null && held !== account) forgetTab();
  const mine = (owner: string | null) => !owner || owner === account;
  if (!mine(readRaw("local", OWN.owner)) || !mine(readRaw("session", OWN.owner))) forgetLocalData();
  else if (personalArea() === "session" && readRaw("session", OWN.owner) === null) moveOwn("local", "session");
  if (ownerStore.get() !== account) ownerStore.set(account);
  held = account;
  clearSessionNotice();
}

/**
 * "Keep me signed in on this device", switched while signed in: the session and
 * the own things move. (Off: first offline.ts waitInThisTab.)
 */
export function keepSession(keep: boolean) {
  const s = currentSession();
  if (!s) return;
  const from = personalArea();
  saveSession(s, { keep });
  if (personalArea() !== from) moveOwn(from, personalArea());
  if (!keep) deleteOffline(); // (nothing of it opens without the switch)
}

// ---- how the session ended, for the sign-in screen ---------------------------------

export type SessionEnd = "signed-out" | "ended" | "deleted";

export interface SessionNotice {
  id: number;
  reason: SessionEnd;
  /** Unfinished uploads that were stopped. */
  stopped: number;
}

let notice: SessionNotice | null = null;
let noticeId = 0;
const noticeListeners = new Set<() => void>();

function setNotice(next: SessionNotice | null) {
  notice = next;
  noticeListeners.forEach((l) => l());
}

export const noticeStore = {
  subscribe(l: () => void) {
    noticeListeners.add(l);
    return () => {
      noticeListeners.delete(l);
    };
  },
  get: () => notice,
  getServer: (): SessionNotice | null => null,
};

export function clearSessionNotice() {
  if (notice) setNotice(null);
}

/** Uploads stopped when the session changed without passing through `endSession`. */
export function noteStoppedUploads(n: number) {
  if (n <= 0 || currentSession()) return;
  setNotice({ id: ++noticeId, reason: notice?.reason ?? "ended", stopped: (notice?.stopped ?? 0) + n });
}

/**
 * The one way a session ends on this device: Sign out, Sign out everywhere,
 * Disconnect, a deleted account, and a 401 for the token that is still current.
 * What has to go goes first, then the session; the app shows its sign-in screen.
 */
export function endSession(reason: SessionEnd) {
  const stopped = reason === "ended" ? forgetTab(true) : forgetLocalData();
  sessionStore.clear();
  setNotice({ id: ++noticeId, reason, stopped });
}
