// Keeping an opened document on this phone, quietly, after it is on the screen:
// a text at once, a book chapter by chapter with the pictures and styles its
// chapters name.
import { AppState } from "react-native";

import { bookFileRequest, getBookText, getManifest, getText } from "../services/network";
import { chapterText, filesIn } from "./bookFiles";
import { KEEP_BYTES, readBookFile, removeDocument, saveBookFile, saveDocument, savedDocument } from "./offline";
import { signedInStill } from "./person";

/** One book may take a quarter of the room, a file of it 8 MB. */
const BOOK_BYTES = KEEP_BYTES / 4;
const FILE_BYTES = 8 * 1024 * 1024;

// (With the screen off Android runs no timers, and nobody is disturbed then.)
const pause = (ms) => (AppState.currentState === "active" ? new Promise((r) => setTimeout(r, ms)) : Promise.resolve());

/**
 * what: { id, doc, stamp, text | manifest }. Until the reader closes (`signal`) or
 * the person signs out. true: all of it is here now.
 */
async function keep(what, { signal, still = signedInStill(), pinned = false }) {
  try {
    return await copy(what, () => still() && !signal?.aborted, pinned);
  } finally {
    if (!still()) await removeDocument(what.id); // what was being written while the copies were cleared away
  }
}

async function copy({ id, doc, stamp, text = null, manifest = null }, go, pinned) {
  const before = await savedDocument(id);
  if (!go()) return false;
  const current = before?.stamp === stamp ? before : null;
  const record = {
    id,
    doc,
    stamp,
    complete: current?.complete ?? false,
    bytes: current?.bytes ?? 0,
    usedAt: Date.now(),
    pinned: pinned || Boolean(before?.pinned),
    files: current?.files ?? {},
  };
  if (text) {
    return saveDocument({ ...record, complete: true, bytes: text.text.length * 2 }, current?.complete ? null : { text });
  }
  if (!(await saveDocument(record, current ? null : { manifest }))) return false;
  return record.complete || copyBook(record, manifest, go);
}

async function copyBook(record, manifest, go) {
  const chapters = new Set(manifest.spine.map((s) => s.href));
  const queue = [...chapters];
  const seen = new Set();
  let bytes = Object.values(record.files).reduce((n, f) => n + f.size, 0);
  let fresh = 0;
  const note = (done) => saveDocument({ ...record, bytes, complete: done });
  while (queue.length) {
    const path = queue.shift();
    if (seen.has(path)) continue;
    seen.add(path);
    if (!go()) return false;
    const readable = chapters.has(path) || /\.css$/i.test(path);
    let text = null;
    if (record.files[path]) {
      if (readable) text = await readBookFile(record, path);
    } else {
      if (bytes > BOOK_BYTES) return false;
      let from;
      try {
        from = readable ? { text: (text = await (chapters.has(path) ? chapterText : getBookText)(record.id, path)) } : { ...(await bookFileRequest(record.id, path)), most: FILE_BYTES };
      } catch (e) {
        if (chapters.has(path)) throw e; // without a chapter it isn't complete
        continue; // a file the book names and doesn't have
      }
      if (!go()) return false;
      const kept = await saveBookFile(record, path, from);
      if (kept) {
        record.files = { ...record.files, [path]: kept };
        bytes += kept.size;
        fresh += 1;
        if (fresh % 10 === 0) await note(false);
      } else if (chapters.has(path)) return false; // no room
      // One file at a time, with air between them: the person is reading.
      await pause(60);
    }
    if (text !== null) queue.push(...filesIn(path, text).filter((f) => !seen.has(f)));
  }
  return note(true);
}

export function keepOffline(what, signal) {
  pause(1500)
    .then(() => (signal.aborted ? null : keep(what, { signal })))
    .catch(() => {}); // offline, or full: the next opening goes on
}

/** "Keep on this device", in the library. false: there was no room for all of it; null: signed out meanwhile. */
export async function keepNow(doc) {
  const { id } = doc;
  const still = signedInStill();
  const content = doc.type === "epub" ? { manifest: await getManifest(id) } : { text: await getText(id) };
  const all = await keep({ id, doc, stamp: doc.ingestFinishedAt ?? null, ...content }, { still, pinned: true });
  return still() ? all : null;
}
