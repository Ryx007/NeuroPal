"use client";
// Pictures of covers: asked for once with the session (an <img> can't send
// it), kept on this device, a few at a time so a full library doesn't hold up
// everything else.
import { useCallback, useSyncExternalStore } from "react";
import { fetchCover } from "./documents";
import { onForget } from "./localData";
import { saveCover, savedCover } from "./offline";

const AT_ONCE = 4;
/** Sharp at 190 px on a phone's screen, small enough to keep. */
const WIDTH = 400;

/** id|stamp → object URL; null = there is none, undefined = not known yet. */
const urls = new Map<string, string | null>();
const wanted = new Map<string, { id: string; stamp: string }>();
const listeners = new Set<() => void>();
let running = 0;

const tell = () => listeners.forEach((l) => l());

async function load(id: string, stamp: string): Promise<string | null | undefined> {
  const saved = await savedCover(id);
  if (saved && saved.stamp === stamp) return saved.blob ? URL.createObjectURL(saved.blob) : null;
  try {
    const blob = await fetchCover(id, WIDTH);
    void saveCover(id, stamp, blob);
    return blob ? URL.createObjectURL(blob) : null;
  } catch {
    // Not now (busy, offline): an old picture is better than none.
    return saved?.blob ? URL.createObjectURL(saved.blob) : undefined;
  }
}

function next() {
  while (running < AT_ONCE && wanted.size) {
    const [key, { id, stamp }] = wanted.entries().next().value as [string, { id: string; stamp: string }];
    wanted.delete(key);
    running += 1;
    void load(id, stamp).then((url) => {
      running -= 1;
      if (url !== undefined) urls.set(key, url);
      tell();
      next();
    });
  }
}

/** The cover's address for an <img>, or null while (or when) there is none. */
export function useCover(id: string | null, stamp: string): string | null {
  const key = id ? `${id}|${stamp}` : null;
  const subscribe = useCallback(
    (l: () => void) => {
      listeners.add(l);
      if (id && key && !urls.has(key) && !wanted.has(key)) {
        wanted.set(key, { id, stamp });
        next();
      }
      return () => {
        listeners.delete(l);
        // Scrolled past before its turn came.
        if (key) wanted.delete(key);
      };
    },
    [id, key, stamp],
  );
  const get = useCallback(() => (key ? (urls.get(key) ?? null) : null), [key]);
  return useSyncExternalStore(subscribe, get, () => null);
}

onForget(() => {
  for (const url of urls.values()) if (url) URL.revokeObjectURL(url);
  urls.clear();
  wanted.clear();
  tell();
});
