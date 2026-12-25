// Files on their way into the library, one after the other: how far each is, a
// way to stop it, and one that is already on its way isn't sent twice (EXA-22).
// If the app is ended meanwhile, the next start still shows what didn't arrive.
import AsyncStorage from "@react-native-async-storage/async-storage";
import { useSyncExternalStore } from "react";

import { uploadDocument } from "../../services/network";
import { appStore } from "../../store";
import { phone } from "../../store/phone";
import { addDocument } from "../../store/slices/librarySlice";
import { announce } from "../../services/announce";

const KEY = "np.uploads.v1";
const KINDS = ["pdf", "epub", "docx", "pptx", "txt", "md", "markdown", "djvu", "djv"];
export const KINDS_IN_WORDS = "PDF, EPUB, Word, slides, Markdown, plain text or DjVu";
const canRead = (name) => KINDS.includes(/\.([A-Za-z0-9]+)$/.exec(name || "")?.[1].toLowerCase());

let items = []; // { key, asset, state: "waiting" | "sending" | "failed", progress, error }
let count = 0;
let current = null; // { key, stop }
const listeners = new Set();

function set(next) {
  items = next;
  listeners.forEach((fn) => fn());
}
const change = (key, patch) => set(items.map((i) => (i.key === key ? { ...i, ...patch } : i)));

function keep() {
  const waiting = items.map(({ asset: { name, uri, size, mimeType } }) => ({ name, uri, size, mimeType }));
  AsyncStorage.setItem(KEY, JSON.stringify({ who: phone.who(), waiting })).catch(() => {});
}

async function next() {
  if (current) return;
  const item = items.find((i) => i.state === "waiting");
  if (!item) return;
  const stop = new AbortController();
  current = { key: item.key, stop };
  change(item.key, { state: "sending", progress: 0, error: null });
  try {
    const doc = await uploadDocument(item.asset, {
      signal: stop.signal,
      onProgress: (p) => {
        const step = Math.floor(p * 50) / 50; // fifty steps are enough to see
        if (items.find((i) => i.key === item.key)?.progress !== step) change(item.key, { progress: step });
      },
    });
    set(items.filter((i) => i.key !== item.key));
    appStore.dispatch(addDocument(doc));
    announce(`“${doc.title || item.asset.name}” is in your library.`);
  } catch (error) {
    if (error.cancelled) set(items.filter((i) => i.key !== item.key));
    else {
      change(item.key, { state: "failed", error: error.message });
      announce(`“${item.asset.name}” wasn’t added. ${error.message}`);
    }
  } finally {
    current = null;
    keep();
    next();
  }
}

/** Picked files join the line. Returns the names that can't be read, and those already on their way. */
export function addFiles(assets) {
  const wrong = [];
  const twice = [];
  const fresh = [];
  for (const asset of assets) {
    const same = [...items, ...fresh].find((i) => i.asset.name === asset.name && i.asset.size === asset.size && i.state !== "failed");
    if (!canRead(asset.name)) wrong.push(asset.name);
    else if (same) twice.push(asset.name);
    else fresh.push({ key: `u${(count += 1)}`, asset, state: "waiting", progress: 0, error: null });
  }
  // One that failed before and is picked again takes its old card's place.
  set([...items.filter((i) => !fresh.some((f) => f.asset.name === i.asset.name && i.state === "failed")), ...fresh]);
  keep();
  next();
  return { wrong, twice };
}

export function stopUpload(key) {
  if (current?.key === key) current.stop.abort();
  else {
    set(items.filter((i) => i.key !== key));
    keep();
  }
}
export function retryUpload(key) {
  change(key, { state: "waiting" });
  next();
}

/** At the start: what the last run of the app didn't finish. */
export async function restoreUploads() {
  try {
    const { who, waiting } = JSON.parse((await AsyncStorage.getItem(KEY)) || "{}");
    if (!waiting?.length || who !== phone.who() || items.length) return;
    // (a file picked in a browser is gone with its page)
    set(waiting.filter((a) => a.uri && !/^(blob|data):/.test(a.uri)).map((asset) => ({ key: `u${(count += 1)}`, asset, state: "failed", progress: 0, error: "NeuroPal was closed before it arrived." })));
  } catch {
    // nothing readable: nothing to show
  }
}

/** After a sign-out: they were for the last account. */
export function forgetUploads() {
  current?.stop.abort();
  set([]);
  AsyncStorage.removeItem(KEY).catch(() => {});
}

const subscribe = (fn) => {
  listeners.add(fn);
  return () => listeners.delete(fn);
};
export const uploads = () => items;
export const useUploads = () => useSyncExternalStore(subscribe, uploads, uploads);
