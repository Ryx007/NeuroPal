// Small external stores backed by Web Storage, read with useSyncExternalStore.
//
// - The server (static export) and the first client render use `fallback`,
//   so hydration always matches the exported HTML; React then re-renders
//   with the stored value.
// - Every storage access is wrapped: private windows, blocked site data or a
//   full quota fall back to an in-memory value for this page.
// - `get` reads the storage itself, so a change made from what it says never
//   undoes one that another tab made a moment ago; the `storage` event only
//   says when to look again.
import { useSyncExternalStore } from "react";

type Listener = () => void;
type Area = "local" | "session";

export interface StoredValue<T> {
  subscribe(listener: Listener): () => void;
  get(): T;
  getServer(): T;
  set(value: T): void;
  clear(): void;
}

function storageArea(area: Area): Storage | null {
  try {
    return area === "local" ? window.localStorage : window.sessionStorage;
  } catch {
    return null;
  }
}

export function readRaw(area: Area, key: string): string | null {
  try {
    return storageArea(area)?.getItem(key) ?? null;
  } catch {
    return null;
  }
}

export function writeRaw(area: Area, key: string, raw: string | null): boolean {
  try {
    const s = storageArea(area);
    if (!s) return false;
    if (raw === null) s.removeItem(key);
    else s.setItem(key, raw);
    return true;
  } catch {
    return false;
  }
}

export function createStoredValue<T>(options: {
  key: string;
  /** A function where it depends on the session (lib/api.ts personalArea). */
  area: Area | (() => Area);
  fallback: T;
  parse: (raw: string) => T;
  serialize?: (value: T) => string;
}): StoredValue<T> {
  const { key, fallback, parse } = options;
  const area = () => (typeof options.area === "function" ? options.area() : options.area);
  const serialize = options.serialize ?? ((v: T) => JSON.stringify(v));
  const listeners = new Set<Listener>();
  let cache: { raw: string | null; value: T } | null = null;
  /** What storage refused to take: true for this page until it takes something again. */
  let refused: { raw: string | null } | null = null;

  const emit = () => listeners.forEach((l) => l());
  const onStorage = (e: StorageEvent) => {
    if (e.key !== null && e.key !== key) return;
    refused = null;
    emit();
  };
  const write = (raw: string | null) => {
    refused = writeRaw(area(), key, raw) ? null : { raw };
    emit();
  };

  return {
    subscribe(listener) {
      listeners.add(listener);
      if (listeners.size === 1) window.addEventListener("storage", onStorage);
      return () => {
        listeners.delete(listener);
        if (listeners.size === 0) window.removeEventListener("storage", onStorage);
      };
    },
    get() {
      if (typeof window === "undefined") return fallback;
      const raw = refused ? refused.raw : readRaw(area(), key);
      if (!cache || cache.raw !== raw) {
        let value = fallback;
        if (raw !== null) {
          try {
            value = parse(raw);
          } catch {
            value = fallback;
          }
        }
        cache = { raw, value };
      }
      return cache.value;
    },
    getServer() {
      return fallback;
    },
    set: (value) => write(serialize(value)),
    clear: () => write(null),
  };
}

export function useStored<T>(store: StoredValue<T>): T {
  return useSyncExternalStore(store.subscribe, store.get, store.getServer);
}

// ---- small shared hooks ---------------------------------------------------

const noop = () => () => {};

// false while rendering on the server / hydrating, true afterwards.
export function useHydrated(): boolean {
  return useSyncExternalStore(
    noop,
    () => true,
    () => false,
  );
}

function mediaStore(query: string) {
  return {
    subscribe(listener: Listener) {
      let mq: MediaQueryList | null = null;
      try {
        mq = window.matchMedia(query);
      } catch {
        return () => {};
      }
      mq.addEventListener("change", listener);
      return () => mq?.removeEventListener("change", listener);
    },
    get() {
      try {
        return window.matchMedia(query).matches;
      } catch {
        return false;
      }
    },
    getServer() {
      return false;
    },
  };
}

const mediaStores = new Map<string, ReturnType<typeof mediaStore>>();

/** Whether a media query matches (false while rendering on the server). */
export function useMedia(query: string): boolean {
  let store = mediaStores.get(query);
  if (!store) mediaStores.set(query, (store = mediaStore(query)));
  return useSyncExternalStore(store.subscribe, store.get, store.getServer);
}

export const usePrefersReducedMotion = (): boolean => useMedia("(prefers-reduced-motion: reduce)");
