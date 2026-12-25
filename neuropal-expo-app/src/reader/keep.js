// Keeping an opened document on this phone, quietly, after it is on the screen:
// a text at once, a book chapter by chapter with the pictures and styles its
// chapters name.
import { AppState } from "react-native";

import { bookFileRequest, getBookText, getManifest, getText } from "../services/network";
import { filesIn } from "./bookFiles";
import { KEEP_BYTES, readBookFile, saveBookFile, saveDocument, savedDocument } from "./offline";

/** One book may take a quarter of the room, a file of it 8 MB. */
const BOOK_BYTES = KEEP_BYTES / 4;
const FILE_BYTES = 8 * 1024 * 1024;

// (With the screen off Android runs no timers, and nobody is disturbed then.)
const pause = (ms) => (AppState.currentState === "active" ? new Promise((r) => setTimeout(r, ms)) : Promise.resolve());

/** what: { id, doc, stamp, text | manifest } */
async function keep(what, signal, pinned = false) {
  const { id, doc, stamp, text = null, manifest = null } = what;
  const before = await savedDocument(id);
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
    await saveDocument({ ...record, complete: true, bytes: text.text.length * 2 }, current?.complete ? null : { text });
    return;
  }
  if (!(await saveDocument(record, current ? null : { manifest })) || record.complete) return;
  await keepBook(record, manifest, signal);
}

async function keepBook(record, manifest, signal) {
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
    if (signal.aborted) return;
    const readable = chapters.has(path) || /\.css$/i.test(path);
    let text = null;
    if (record.files[path]) {
      if (readable) text = await readBookFile(record, path);
    } else {
      if (bytes > BOOK_BYTES) return;
      let from;
      try {
        from = readable ? { text: (text = await getBookText(record.id, path, signal)) } : { ...(await bookFileRequest(record.id, path)), most: FILE_BYTES };
      } catch (e) {
        if (chapters.has(path)) throw e; // without a chapter it isn't complete
        continue; // a file the book names and doesn't have
      }
      const kept = await saveBookFile(record, path, from);
      if (kept) {
        record.files = { ...record.files, [path]: kept };
        bytes += kept.size;
        fresh += 1;
        if (fresh % 10 === 0) await note(false);
      } else if (chapters.has(path)) return; // no room
      // One file at a time, with air between them: the person is reading.
      await pause(60);
    }
    if (text !== null) queue.push(...filesIn(path, text).filter((f) => !seen.has(f)));
  }
  await note(true);
}

export function keepOffline(what, signal) {
  pause(1500)
    .then(() => (signal.aborted ? null : keep(what, signal)))
    .catch(() => {}); // offline, or full: the next opening goes on
}

/** "Keep on this device", in the library. */
export async function keepNow(doc) {
  const { id } = doc;
  const content = doc.type === "epub" ? { manifest: await getManifest(id) } : { text: await getText(id) };
  await keep({ id, doc, stamp: doc.ingestFinishedAt ?? null, ...content }, new AbortController().signal, true);
}
