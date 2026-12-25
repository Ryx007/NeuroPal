// What this browser keeps so that reading works without a connection: the
// documents last opened (their text, or a book's chapters and pictures), the
// library list, covers, the place in each document, and bookmarks and
// highlights with those the server hasn't seen yet.
//
// One IndexedDB database, for one account, used only while the account asked
// to stay signed in on this device. Documents, covers and the list are copies:
// only with Settings › "Keep documents on this device", and gone when the
// session ends. Places and marks are the account's own: they wait here until
// the server has them (localData.ts), or in the tab itself when the session is
// for that tab only. Everything here is best effort: no database (a private
// window, storage refused) means the app works as if nothing was saved.
import { personalArea, sessionKept } from "@/lib/api";
import { OWN, WAITING_KEY } from "@/lib/keys";
import { readRaw, writeRaw } from "@/lib/store";
import { OFFLINE_DB, onForget } from "./localData";
import { currentAccount, personalOpen } from "./owner";
import { prefsStore } from "./prefs";
import { mergeAnnotations, type Annotation } from "./reader/core";
import type { DocumentText, EpubManifest, NPDocument } from "./types";

/** The last 20 documents, up to 200 MB, the oldest go first. */
export const KEEP_DOCUMENTS = 20;
export const KEEP_BYTES = 200 * 1024 * 1024;

export interface SavedDocument {
  id: string;
  doc: NPDocument;
  /** ingestFinishedAt of the text that was saved: an edited note has new text under the same id. */
  stamp: string | null;
  text: DocumentText | null;
  manifest: EpubManifest | null;
  /** Every chapter and picture is here (books are saved bit by bit). */
  complete: boolean;
  bytes: number;
  usedAt: number;
  /** Asked for by name ("Keep on this device"): it isn't cleared away for others. */
  pinned?: boolean;
}

/** One file of a book: a chapter, a style sheet, a picture, a font. (Bytes: a private window in Safari can't keep Blobs.) */
export interface SavedFile {
  id: string;
  path: string;
  type: string;
  data: string | ArrayBuffer;
}

/** The picture of a cover; without data the document has none. */
export interface SavedCover {
  id: string;
  stamp: string;
  type: string;
  data: ArrayBuffer | null;
}

export interface SavedPlace {
  id: string;
  position: number;
  at: string;
  /** The server hasn't heard of it yet. */
  unsent: boolean;
  /** Reader-core place.js: the stamp of the server's place this device last heard of. */
  heard: string | null;
  kind: "text" | "epub";
  /** The chapter it is in, for "Continue reading". */
  chapter?: string;
  /** What the server wants beside it. */
  body: { progress: number; lastWordIndex: number; lastPage: number | null } | null;
}

export interface SavedMarks {
  id: string;
  items: Annotation[];
  /** Ids changed here since the server last answered. */
  dirty: string[];
}

const STORES = ["documents", "files", "places", "marks", "covers", "values"] as const;
type StoreName = (typeof STORES)[number];

let opening: Promise<IDBDatabase | null> | null = null;

const here = () => typeof indexedDB !== "undefined" && personalOpen();
/** The account's own places and marks are kept on this device. */
const ownOn = () => here() && sessionKept();
/** May copies of documents be kept on this device right now? */
export const offlineOn = (): boolean => ownOn() && prefsStore.get().keepDocuments;
const mayUse = (store: StoreName) => (store === "places" || store === "marks" ? ownOn() : offlineOn());

function open(): Promise<IDBDatabase | null> {
  opening ??= new Promise((resolve) => {
    let req: IDBOpenDBRequest;
    try {
      req = indexedDB.open(OFFLINE_DB, 1);
    } catch {
      resolve(null);
      return;
    }
    req.onupgradeneeded = () => {
      const db = req.result;
      for (const name of STORES) {
        if (name === "files") db.createObjectStore(name, { keyPath: ["id", "path"] });
        else db.createObjectStore(name, name === "values" ? undefined : { keyPath: "id" });
      }
    };
    req.onerror = () => resolve(null);
    req.onblocked = () => resolve(null);
    req.onsuccess = () => {
      const db = req.result;
      // Another tab signs out and deletes it: let go at once.
      db.onversionchange = () => {
        db.close();
        opening = null;
      };
      db.onclose = () => {
        opening = null;
      };
      resolve(db);
    };
  });
  return opening;
}

const done = (tx: IDBTransaction) =>
  new Promise<boolean>((resolve) => {
    tx.oncomplete = () => resolve(true);
    tx.onerror = tx.onabort = () => resolve(false);
  });

const asked = <T>(req: IDBRequest<T>) =>
  new Promise<T | null>((resolve) => {
    req.onsuccess = () => resolve(req.result ?? null);
    req.onerror = () => resolve(null);
  });

/** The database, when it may be used and belongs to the account that is signed in. */
async function mine(): Promise<IDBDatabase | null> {
  if (!ownOn()) return null;
  const account = currentAccount();
  const db = await open();
  if (!db || !account) return null;
  try {
    const owner = await asked<string>(db.transaction("values").objectStore("values").get("owner"));
    if (owner !== account) {
      const tx = db.transaction([...STORES], "readwrite");
      if (owner !== null) for (const s of STORES) tx.objectStore(s).clear();
      tx.objectStore("values").put(account, "owner");
      if (!(await done(tx))) return null;
    }
    return currentAccount() === account && ownOn() ? db : null;
  } catch {
    return null;
  }
}

/**
 * Signed in for this tab only, on a device where the same account was signed in
 * for longer before: what it left unsent (its session ended by itself).
 */
async function left(): Promise<IDBDatabase | null> {
  try {
    if (!here() || !(await indexedDB.databases()).some((d) => d.name === OFFLINE_DB)) return null;
    const db = await open();
    return db && (await asked<string>(db.transaction("values").objectStore("values").get("owner"))) === currentAccount() ? db : null;
  } catch {
    return null;
  }
}

async function read<T>(store: StoreName, key: IDBValidKey): Promise<T | null> {
  if (!mayUse(store)) return null;
  const db = await mine();
  if (!db) return null;
  try {
    return await asked<T>(db.transaction(store).objectStore(store).get(key));
  } catch {
    return null;
  }
}

async function write(store: StoreName, value: unknown, key?: IDBValidKey): Promise<boolean> {
  if (!mayUse(store)) return false;
  const db = await mine();
  if (!db) return false;
  try {
    const tx = db.transaction(store, "readwrite");
    tx.objectStore(store).put(value, key);
    return await done(tx);
  } catch {
    return false;
  }
}

// ---- documents ---------------------------------------------------------------------

export const savedDocument = (id: string) => read<SavedDocument>("documents", id);
export const savedFile = (id: string, path: string) => read<SavedFile>("files", [id, path]);

const filesOf = (id: string) => IDBKeyRange.bound([id], [id, []]);

export async function savedDocuments(): Promise<SavedDocument[]> {
  const db = offlineOn() ? await mine() : null;
  if (!db) return [];
  try {
    return (await asked<SavedDocument[]>(db.transaction("documents").objectStore("documents").getAll())) ?? [];
  } catch {
    return [];
  }
}

/** Which documents open without a connection. */
export async function savedIds(): Promise<Set<string>> {
  return new Set((await savedDocuments()).filter((d) => d.complete).map((d) => d.id));
}

export async function saveDocument(d: SavedDocument): Promise<boolean> {
  const before = await savedDocument(d.id);
  // Processed again: the files of the old text are no longer its files.
  if (before && before.stamp !== d.stamp) await removeSaved(d.id);
  const ok = await write("documents", d);
  if (ok) await makeRoom(d.id);
  return ok;
}

export async function saveFile(f: SavedFile): Promise<boolean> {
  return write("files", f);
}

/** It was opened again: it is the last one to go. */
export async function touchSaved(id: string) {
  const d = await savedDocument(id);
  if (d) await write("documents", { ...d, usedAt: Date.now() });
}

export async function removeSaved(id: string): Promise<void> {
  const db = await mine();
  if (!db) return;
  try {
    const tx = db.transaction(["documents", "files"], "readwrite");
    tx.objectStore("documents").delete(id);
    tx.objectStore("files").delete(filesOf(id));
    await done(tx);
  } catch {
    /* it stays; the next clean-up tries again */
  }
}

/** A document deleted from the library: nothing of it stays. */
export async function forgetDocument(id: string): Promise<void> {
  if (lastPlace()?.id === id) writeRaw(personalArea(), OWN.place, null);
  putInTab("places", { id } as SavedPlace, false);
  putInTab("marks", { id } as SavedMarks, false);
  const db = await mine();
  if (!db) return;
  try {
    const tx = db.transaction([...STORES], "readwrite");
    for (const s of ["documents", "places", "marks", "covers"] as const) tx.objectStore(s).delete(id);
    tx.objectStore("files").delete(filesOf(id));
    await done(tx);
  } catch {
    /* best effort */
  }
}

async function makeRoom(keep: string) {
  const all = (await savedDocuments()).sort((a, b) => Number(!!b.pinned) - Number(!!a.pinned) || b.usedAt - a.usedAt);
  let bytes = 0;
  for (const [i, d] of all.entries()) {
    bytes += d.bytes;
    if (d.id !== keep && !d.pinned && (i >= KEEP_DOCUMENTS || bytes > KEEP_BYTES)) await removeSaved(d.id);
  }
}

export async function savedSize(): Promise<{ documents: number; bytes: number }> {
  const all = await savedDocuments();
  return { documents: all.length, bytes: all.reduce((n, d) => n + d.bytes, 0) };
}

async function clearCopies(db: IDBDatabase | null): Promise<void> {
  if (!db) return;
  try {
    const tx = db.transaction(["documents", "files", "covers", "values"], "readwrite");
    for (const s of ["documents", "files", "covers"] as const) tx.objectStore(s).clear();
    tx.objectStore("values").delete("list");
    await done(tx);
  } catch {
    /* best effort */
  }
}

/** Settings › Remove them, or no longer keep documents: every copy goes; places and marks stay. */
export const clearSaved = async (): Promise<void> => clearCopies(await mine());

// ---- the rest -------------------------------------------------------------------------

// The database writes in several steps, and a page that is being closed or
// loaded anew doesn't get to the last one. So the newest place is also written
// in one.
function lastPlace(): SavedPlace | null {
  try {
    const p = JSON.parse(readRaw(personalArea(), OWN.place) ?? "null") as SavedPlace | null;
    return p && typeof p.id === "string" && typeof p.at === "string" && Number.isFinite(p.position) ? p : null;
  } catch {
    return null;
  }
}

const newer = (a: SavedPlace | null, b: SavedPlace | null) => (a && b ? (a.at > b.at ? a : b) : (a ?? b));

// What waits in this tab: { places: {id → …}, marks: {id → only those not sent} }.
interface Waiting {
  places: Record<string, SavedPlace>;
  marks: Record<string, SavedMarks>;
}
function inTab(): Waiting {
  try {
    const w = JSON.parse(readRaw("session", WAITING_KEY) ?? "null") as Partial<Waiting> | null;
    return { places: w?.places ?? {}, marks: w?.marks ?? {} };
  } catch {
    return { places: {}, marks: {} };
  }
}
/** With `wait` false: it doesn't wait any more, or it does so in the database. */
function putInTab<K extends keyof Waiting>(kind: K, value: Waiting[K][string], wait: boolean) {
  if (!personalOpen() || (!wait && readRaw("session", WAITING_KEY) === null)) return;
  const w = inTab();
  if (wait) w[kind][value.id] = value;
  else delete w[kind][value.id];
  writeRaw("session", WAITING_KEY, Object.keys(w.places).length + Object.keys(w.marks).length ? JSON.stringify(w) : null);
}
const together = (a: SavedMarks | null | undefined, b: SavedMarks | null | undefined): SavedMarks | null =>
  a && b ? { id: a.id, items: mergeAnnotations(a.items, b.items), dirty: [...new Set([...a.dirty, ...b.dirty])] } : (a ?? b ?? null);

export async function savedPlace(id: string): Promise<SavedPlace | null> {
  const last = lastPlace();
  return newer(newer(last?.id === id ? last : null, inTab().places[id] ?? null), await read<SavedPlace>("places", id));
}
export async function savePlace(p: SavedPlace) {
  if (lastPlace()?.id === p.id && personalOpen()) writeRaw(personalArea(), OWN.place, JSON.stringify(p));
  putInTab("places", p, p.unsent && !sessionKept());
  await write("places", p);
}
/** The place in the document that is open: it holds even if the page is gone a moment later. */
export function rememberPlace(p: SavedPlace) {
  if (personalOpen()) writeRaw(personalArea(), OWN.place, JSON.stringify(p));
  putInTab("places", p, p.unsent && !sessionKept());
  void write("places", p);
}
export const savedMarks = async (id: string) => together(await read<SavedMarks>("marks", id), inTab().marks[id]);
export async function saveMarks(m: SavedMarks) {
  putInTab("marks", { ...m, items: m.items.filter((a) => m.dirty.includes(a.id)) }, m.dirty.length > 0 && !sessionKept());
  await write("marks", m);
}
export const savedCover = (id: string) => read<SavedCover>("covers", id);
export const saveCover = (c: SavedCover) => write("covers", c);
/** The library as this device saw it last; before it ever did, the documents kept here. */
export async function savedList(): Promise<NPDocument[] | null> {
  const list = await read<NPDocument[]>("values", "list");
  if (list) return list;
  const kept = (await savedDocuments()).map((d) => d.doc);
  return kept.length ? kept : null;
}
export const saveList = (docs: NPDocument[]) => write("values", docs, "list");

/** Places and marks of every document that the server hasn't heard of yet. */
export async function unsent(): Promise<{ places: SavedPlace[]; marks: SavedMarks[] }> {
  if (!personalOpen()) return { places: [], marks: [] };
  const { places, marks } = await unsentHere();
  const tab = inTab();
  const last = lastPlace();
  const all = new Map(places.map((p) => [p.id, p]));
  for (const p of [...Object.values(tab.places), ...(last ? [last] : [])]) all.set(p.id, newer(p, all.get(p.id) ?? null) ?? p);
  const every = new Map(marks.map((m) => [m.id, m]));
  for (const m of Object.values(tab.marks)) every.set(m.id, together(every.get(m.id), m) ?? m);
  return { places: [...all.values()].filter((p) => p.unsent), marks: [...every.values()].filter((m) => m.dirty.length > 0) };
}

/** "Keep me signed in" is about to go off: what still waits on this device waits in this tab instead. */
export async function waitInThisTab() {
  const { places, marks } = await unsent();
  for (const p of places) putInTab("places", p, true);
  for (const m of marks) putInTab("marks", { ...m, items: m.items.filter((a) => m.dirty.includes(a.id)) }, true);
}

async function unsentHere(): Promise<{ places: SavedPlace[]; marks: SavedMarks[] }> {
  const db = sessionKept() ? await mine() : await left();
  if (!db) return { places: [], marks: [] };
  try {
    const tx = db.transaction(["places", "marks"]);
    const [places, marks] = await Promise.all([
      asked<SavedPlace[]>(tx.objectStore("places").getAll()),
      asked<SavedMarks[]>(tx.objectStore("marks").getAll()),
    ]);
    return { places: places ?? [], marks: marks ?? [] };
  } catch {
    return { places: [], marks: [] };
  }
}

/** What was left on this device by a longer session is with the server now, and this one keeps nothing here. */
export function dropLeft() {
  if (sessionKept()) return;
  letGo();
  try {
    indexedDB.deleteDatabase(OFFLINE_DB);
  } catch {
    /* no database here */
  }
}

function letGo() {
  const was = opening;
  opening = null;
  void was?.then((db) => db?.close());
}

onForget((ended) => {
  // The server ended the session: the copies go, the account's places and marks wait.
  if (ended && typeof indexedDB !== "undefined" && sessionKept()) void open().then(clearCopies);
  // Signed out: localData.ts deletes the database; let go of it first.
  else letGo();
});
