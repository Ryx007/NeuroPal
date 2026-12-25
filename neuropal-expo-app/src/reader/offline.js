// What this phone keeps so that reading works without a connection, as files:
//
//   np/documents<who>/<id>.json            what is kept of a document
//                     <id>.text.json       a text document's words
//                     <id>.manifest.json   a book's table of files and contents
//                     <id>/7.xhtml …       a book's chapters, styles, pictures
//   np/covers<who>/…                       covers
//   np/places<who>/<id>.json               the place in a document
//   np/marks<who>/<id>.json                bookmarks and highlights
//
// <who> is the account (store/persist.js: ""  for the first one, "@<id>").
// Documents and covers are copies: the last 20, up to 200 MB, and none after a
// sign-out. Places and marks are the person's own: they wait here until the
// server has them. All of it is best effort: with no room left the reader works
// as if nothing was kept.
import { Platform } from "react-native";

import { fileStore } from "../services/fileStore";
import { phone } from "../store/phone";

export const KEEP_DOCUMENTS = 20;
export const KEEP_BYTES = 200 * 1024 * 1024;

const web = Platform.OS === "web";
const FS = () => require("expo-file-system/legacy");

const stores = new Map();
/** The folder of the account that is here; null = nobody is. */
function folder(name) {
  const who = phone.space();
  if (who === null) return null;
  if (!stores.has(name + who)) stores.set(name + who, fileStore(name + who));
  return stores.get(name + who);
}

async function read(name, id) {
  const store = folder(name);
  if (!store) return null;
  try {
    return await store.read(id);
  } catch (error) {
    // There, but damaged: out of the way, not written over.
    if (error instanceof SyntaxError) await store.setAside(id).catch(() => {});
    return null;
  }
}

async function write(name, id, value) {
  try {
    const store = folder(name);
    if (!store) return false;
    await store.write(id, value);
    return true;
  } catch {
    return false;
  }
}

const drop = (name, id) => folder(name)?.remove(id).catch(() => {});

async function all(name) {
  const ids = await folder(name)?.ids();
  const items = await Promise.all((ids || []).filter((id) => !id.includes(".")).map((id) => read(name, id)));
  return items.filter(Boolean);
}

// ---- places and marks ---------------------------------------------------------

/** { id, position, at, unsent, chapter, body } */
export const savedPlace = (id) => read("places", id);
export const savePlace = (place) => write("places", place.id, place);
/** { id, items, dirty: [ids changed since the server last answered] } */
export const savedMarks = (id) => read("marks", id);
export const saveMarks = (marks) => write("marks", marks.id, marks);

/** Everything the server hasn't heard of yet. */
export async function unsent() {
  const [places, marks] = await Promise.all([all("places"), all("marks")]);
  return { places: places.filter((p) => p.unsent), marks: marks.filter((m) => m.dirty?.length) };
}

// ---- documents ------------------------------------------------------------------

/**
 * { id, doc, stamp, complete, bytes, usedAt, pinned, files: { path: { name, type, size } } }
 * stamp: ingestFinishedAt of what was kept: an edited note has new text under the same id.
 */
export const savedDocument = (id) => read("documents", id);
export const savedDocuments = () => all("documents");
/** A text document's answer of /text, or a book's manifest. */
export const savedText = (id) => read("documents", `${id}.text`);
export const savedManifest = (id) => read("documents", `${id}.manifest`);

const filesOf = (id) => `${FS().documentDirectory}np/documents${phone.space()}/${id}/`;

export async function removeDocument(id) {
  await Promise.all([drop("documents", id), drop("documents", `${id}.text`), drop("documents", `${id}.manifest`)]);
  if (!web && phone.space() !== null) await FS().deleteAsync(filesOf(id), { idempotent: true }).catch(() => {});
}

/** `content`: { text } or { manifest }, when it is new. */
export async function saveDocument(record, content = null) {
  const before = await savedDocument(record.id);
  // Processed again: the files of the old text are no longer its files.
  if (before && before.stamp !== record.stamp) await removeDocument(record.id);
  if (content?.text && !(await write("documents", `${record.id}.text`, content.text))) return false;
  if (content?.manifest && !(await write("documents", `${record.id}.manifest`, content.manifest))) return false;
  const ok = await write("documents", record.id, record);
  if (ok) await makeRoom(record.id);
  return ok;
}

/** It was opened again: it is the last one to go. */
export async function touchDocument(id) {
  const record = await savedDocument(id);
  if (record) await write("documents", id, { ...record, usedAt: Date.now() });
}

async function makeRoom(keep) {
  const list = (await savedDocuments()).sort((a, b) => Number(!!b.pinned) - Number(!!a.pinned) || b.usedAt - a.usedAt);
  let bytes = 0;
  for (const [i, d] of list.entries()) {
    bytes += d.bytes;
    if (d.id !== keep && !d.pinned && (i >= KEEP_DOCUMENTS || bytes > KEEP_BYTES)) await removeDocument(d.id);
  }
}

/** Deleted in the library: nothing of it stays. */
export async function forgetDocument(id) {
  await Promise.all([removeDocument(id), drop("places", id), drop("marks", id)]);
}

/** Signed out: the copies go. Places and marks wait for their account. */
export async function removeCopies() {
  await Promise.all([folder("documents")?.clear().catch(() => {}), folder("covers")?.clear().catch(() => {})]);
}

// ---- a book's files ---------------------------------------------------------------

const TYPES = { xhtml: "application/xhtml+xml", html: "text/html", htm: "text/html", xml: "application/xml", css: "text/css", png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif", webp: "image/webp", svg: "image/svg+xml", avif: "image/avif", ttf: "font/ttf", otf: "font/otf", woff: "font/woff", woff2: "font/woff2" };
export const typeOf = (path) => TYPES[/\.([A-Za-z0-9]+)$/.exec(path)?.[1].toLowerCase()] || "application/octet-stream";

/**
 * Put one file of a book on the phone. `from`: { text } or { url, headers }.
 * Returns what belongs in record.files, or null when it couldn't be kept.
 */
export async function saveBookFile(record, path, from) {
  const name = `${Object.keys(record.files).length}.${/\.([A-Za-z0-9]{1,5})$/.exec(path)?.[1].toLowerCase() || "bin"}`;
  try {
    if (web) {
      if (from.text === undefined || !(await write("documents", `${record.id}.${name}`, from.text))) return null;
      return { name, size: from.text.length * 2 };
    }
    const dir = filesOf(record.id);
    await FS().makeDirectoryAsync(dir, { intermediates: true });
    if (from.text !== undefined) {
      await FS().writeAsStringAsync(dir + name, from.text);
      return { name, size: from.text.length * 2 };
    }
    const { status } = await FS().downloadAsync(from.url, dir + name, { headers: from.headers });
    const { size = 0 } = status === 200 ? await FS().getInfoAsync(dir + name) : {};
    if (status !== 200 || !size || size > from.most) {
      await FS().deleteAsync(dir + name, { idempotent: true });
      return null;
    }
    return { name, size };
  } catch {
    return null;
  }
}

/** A saved file: its text, or with `asData` its data: address. null when it isn't here. */
export async function readBookFile(record, path, { asData = false } = {}) {
  const file = record?.files?.[path];
  if (!file) return null;
  try {
    if (web) return asData ? null : await read("documents", `${record.id}.${file.name}`);
    if (!asData) return await FS().readAsStringAsync(filesOf(record.id) + file.name);
    return `data:${typeOf(path)};base64,${await FS().readAsStringAsync(filesOf(record.id) + file.name, { encoding: "base64" })}`;
  } catch {
    return null;
  }
}

// ---- covers -------------------------------------------------------------------------

/** Where a cover is kept; `stamp` changes when the document does. null in a browser. */
export function coverPath(id, stamp) {
  if (web || phone.space() === null) return null;
  return { folder: `${FS().documentDirectory}np/covers${phone.space()}/`, name: `${id}-${Date.parse(stamp || "") || 0}.jpg` };
}
