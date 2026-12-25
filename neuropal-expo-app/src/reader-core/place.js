// GENERATED from packages/reader/src: do not edit here.
// Change packages/reader, then run: node packages/reader/scripts/sync.js
// Where the person is in one open document, and who gets told.
//
// Every app lost places in its own way: a failed request read as "start at 0"
// and saved; a phone in a pocket writing its old page over the one reached on
// the laptop. So the rules live here once, as plain functions: a state and an
// event in, a new state and what to do out. No clock, no network.
//
//   let s = openPlace({ device })             device = what this device saved ({position, at, heard, unsent}), or null
//   s = placeKnown(s, server)                 the server answered: {position, at} or null (never opened)
//   s = placeMoved(s, position, now, how)     how: "turn" | "voice" | "jump" | "scroll"
//   const body = placeToSend(s)               what to PATCH, or null
//   s = placeSent(s, body, answer)            it arrived; answer = the session the server stored
//
// After placeKnown or placeSent, `s.go` says that the page has to move to
// s.position (a newer place from another device); clear it with placeShown.
//
// The newest place counts. But who reads without a connection doesn't know what
// was read elsewhere, and must not wipe it out unseen: `heard` is the stamp of
// the server's place this device last heard of. If the server's is from after
// that, a document that is open offers the way there (`back`), and a kept place
// waits until its document is opened (placeMayGo).
import { newerPlace } from "./index.js";

/** @typedef {{position:number, at:string}} Place */

/** The document is being opened. `device`: the place kept on this device, or null. */
export function openPlace({ device = null } = {}) {
  return {
    position: device ? device.position : 0,
    at: device ? device.at : null,
    // Does anybody (this device, the server) know where the person was?
    known: device !== null,
    // The stamp of the server's place this device last heard of.
    heard: device?.heard ?? null,
    // The place still has to go to the server.
    unsent: Boolean(device?.unsent),
    // Did the person or the voice move in this app since it was opened?
    moved: false,
    // The page has to be taken to `position`.
    go: false,
    // "Back to page …": where the person was reading before a jump.
    back: null,
    // Turns since the last jump: a few of them, and this is where they read now.
    settled: 3,
    // Seconds read and not sent yet.
    seconds: 0,
  };
}

/** The server has answered. null = it has no place for this document. */
export function placeKnown(s, server) {
  const known = { ...s, known: true, heard: server?.at ?? s.heard };
  if (!server || !server.at) {
    // Only this device has one: the server should have it too.
    return s.at ? { ...known, unsent: true } : known;
  }
  if (!s.at) return { ...known, position: server.position, at: server.at, go: server.position !== s.position };
  const newer = newerPlace({ position: s.position, at: s.at }, server);
  if (newer.at === s.at && newer.position === s.position) {
    return { ...known, unsent: s.unsent || server.at !== s.at || server.position !== s.position, back: missed(s, server) ? server.position : s.back };
  }
  const elsewhere = server.position !== s.position;
  return {
    ...known,
    position: server.position,
    at: server.at,
    unsent: false,
    go: elsewhere,
    // They were reading here: leave the way back.
    back: elsewhere && s.moved ? s.position : s.back,
    settled: elsewhere ? 0 : s.settled,
  };
}

/** Read somewhere else since this device last heard of it, without a word about it here. */
const missed = (mine, server) => server.position !== mine.position && server.at !== mine.at && (!mine.heard || server.at > mine.heard);

/**
 * May a place that was kept here go to the server while its document is closed?
 * Not over one from another device that the person hasn't seen here.
 */
export const placeMayGo = (kept, server) => !server || !server.at || !missed(kept, server);

/**
 * The person or the voice is somewhere else now. Not for a new layout (type
 * size, window): that shows the same place in another way.
 */
export function placeMoved(s, position, now, how = "turn") {
  if (position === s.position && s.moved) return s;
  const jump = how === "jump";
  return {
    ...s,
    position,
    at: s.at && s.at > now ? laterBy1(s.at) : now,
    known: true,
    moved: true,
    unsent: true,
    go: false,
    // Looking around with several jumps keeps the place where reading stopped.
    back: jump && s.settled >= 3 ? s.position : s.back,
    settled: jump ? 0 : Math.min(3, s.settled + 1),
  };
}

const laterBy1 = (iso) => new Date(Date.parse(iso) + 1).toISOString();

export const placeRead = (s, seconds) => ({ ...s, seconds: s.seconds + Math.max(0, seconds) });
export const placeShown = (s) => ({ ...s, go: false });
/** The way back was used, or closed. */
export const placeBackDone = (s) => ({ ...s, back: null, settled: 3 });

/**
 * What the server should be told, or null when there is nothing: never a
 * place nobody knows, never one that only was loaded.
 */
export function placeToSend(s) {
  const seconds = Math.floor(s.seconds);
  if (s.known && s.unsent && s.at) return { position: s.position, at: s.at, seconds };
  return seconds >= 5 ? { position: null, at: null, seconds } : null;
}

/** The server has stored it and says what holds now ({position, at}, or null from an older server). */
export function placeSent(s, sent, answer) {
  const left = { ...s, seconds: Math.max(0, s.seconds - sent.seconds), heard: answer?.at ?? sent.at ?? s.heard };
  // Moved again while it was on its way: that still has to go.
  if (sent.at && s.at === sent.at && s.position === sent.position) left.unsent = false;
  return answer && answer.at && s.at && answer.at > s.at ? placeKnown(left, answer) : left;
}

// ---- the server's numbers ---------------------------------------------------------

/** GET/PATCH …/progress → {position, at}, or null when it was never opened. kind: "text" | "epub" */
export function placeFromSession(session, kind, pack) {
  if (!session) return null;
  const at = session.positionAt || session.lastOpenedAt;
  const word = Number.isFinite(session.lastWordIndex) ? Math.max(0, Math.floor(session.lastWordIndex)) : null;
  if (!at || word === null) return null;
  const iso = new Date(at).toISOString();
  if (kind !== "epub") return { position: word, at: iso };
  return { position: pack(Number.isFinite(session.lastPage) ? Math.max(0, Math.floor(session.lastPage)) : 0, word), at: iso };
}
