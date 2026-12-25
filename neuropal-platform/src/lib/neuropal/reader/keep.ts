// Saving an opened document on this device, quietly, after it is on the
// screen: a text at once, a book chapter by chapter with the pictures and
// styles its chapters name.
import { epubManifest, epubPath, fetchBookFile, getText } from "../documents";
import { KEEP_BYTES, offlineOn, saveDocument, savedDocument, savedFile, saveFile, type SavedDocument } from "../offline";
import { docId, type DocumentText, type EpubManifest, type NPDocument } from "../types";
import { filesIn } from "./bookFiles";

/** One book may take a quarter of the room, a file of it 8 MB. */
const BOOK_BYTES = KEEP_BYTES / 4;
const FILE_BYTES = 8 * 1024 * 1024;

const pause = (ms: number, signal: AbortSignal) =>
  new Promise<void>((resolve) => {
    const t = window.setTimeout(resolve, ms);
    signal.addEventListener("abort", () => (window.clearTimeout(t), resolve()), { once: true });
  });

export interface Keepable {
  id: string;
  doc: NPDocument;
  stamp: string | null;
  text: DocumentText | null;
  manifest: EpubManifest | null;
}

async function keep(what: Keepable, signal: AbortSignal, pinned = false) {
  const before = await savedDocument(what.id);
  const current = before && before.stamp === what.stamp ? before : null;
  const record: SavedDocument = {
    ...what,
    complete: current?.complete ?? false,
    bytes: current?.bytes ?? 0,
    usedAt: Date.now(),
    pinned: pinned || before?.pinned,
  };
  if (what.text) {
    await saveDocument({ ...record, complete: true, bytes: what.text.text.length * 2 });
    return;
  }
  if (!what.manifest || !(await saveDocument(record)) || record.complete) return;
  await keepBook(record, what.manifest, signal);
}

export function keepOffline(what: Keepable, signal: AbortSignal): void {
  if (!offlineOn()) return;
  void pause(1500, signal)
    .then(() => (signal.aborted ? undefined : keep(what, signal)))
    .catch(() => undefined); // offline, or full: the next opening goes on
}

/** "Keep on this device", from the library. */
export async function keepNow(doc: NPDocument): Promise<void> {
  const id = docId(doc);
  const epub = doc.type === "epub";
  const [text, manifest] = epub ? [null, await epubManifest(id)] : [await getText(id), null];
  await keep({ id, doc, stamp: doc.ingestFinishedAt ?? null, text, manifest }, new AbortController().signal, true);
}

const sizeOf = (data: string | ArrayBuffer) => (typeof data === "string" ? data.length * 2 : data.byteLength);

async function keepBook(record: SavedDocument, manifest: EpubManifest, signal: AbortSignal) {
  let bytes = 0;
  const seen = new Set<string>();
  const queue = manifest.spine.map((s) => s.href);
  const chapters = new Set(queue);
  while (queue.length) {
    const path = queue.shift() as string;
    if (seen.has(path)) continue;
    seen.add(path);
    if (signal.aborted || !offlineOn()) return;
    const readable = chapters.has(path) || /\.css$/i.test(path);
    const have = await savedFile(record.id, epubPath(path));
    let text = typeof have?.data === "string" ? have.data : null;
    if (have) bytes += sizeOf(have.data);
    else {
      let res: Response;
      try {
        res = await fetchBookFile(record.id, path, signal);
      } catch (e) {
        if (chapters.has(path)) throw e; // without a chapter it isn't complete
        continue; // a picture the book names and doesn't have
      }
      const type = res.headers.get("Content-Type") || "";
      const raw = await res.arrayBuffer();
      if (raw.byteLength > FILE_BYTES || bytes + raw.byteLength > BOOK_BYTES) {
        if (chapters.has(path)) return;
        continue;
      }
      if (readable) text = new TextDecoder().decode(raw);
      const data = text ?? raw;
      bytes += sizeOf(data);
      if (!(await saveFile({ id: record.id, path: epubPath(path), type, data }))) return;
      // One file at a time, with air between them: the person is reading.
      await pause(60, signal);
    }
    if (text !== null) queue.push(...filesIn(path, text).filter((f) => !seen.has(f)));
  }
  await saveDocument({ ...record, complete: true, bytes });
}
