// On-device app preferences (not part of the synced look): the voice, the
// keyboard shortcuts, how the library lists things, what is kept offline.
// How the reader looks is in reader/settings.ts.
import { createStoredValue, useStored } from "@/lib/store";

/** Library order. */
export type LibrarySort = "recent" | "added" | "title" | "author";
export type LibraryView = "covers" | "list";

export interface AppPrefs {
  /** The voice picked for a language: { en: voiceURI, it: … }. "*" is one picked before this was kept per language. */
  voices: Record<string, string>;
  /** Read-aloud speed, in real words per minute (tts.ts measures the voice). */
  wordsPerMinute: number;
  /** 0.5–2 (utterance.pitch). */
  pitch: number;
  /** What the voice does at an equation. */
  equations: "say" | "skip";
  /** Single-key shortcuts (g h, c, ?, and the reader's letters). Off for anyone they get in the way of (WCAG 2.1.4). */
  shortcuts: boolean;
  librarySort: LibrarySort;
  libraryView: LibraryView;
  /** Save the documents that were opened on this device (offline.ts). Only counts while "Keep me signed in" is on. */
  keepDocuments: boolean;
}

export const DEFAULT_PREFS: AppPrefs = {
  voices: {},
  wordsPerMinute: 180,
  pitch: 1,
  equations: "say",
  shortcuts: true,
  librarySort: "recent",
  libraryView: "covers",
  keepDocuments: true,
};

export const WPM = { min: 80, max: 450, step: 10 };

const clamp = (n: unknown, lo: number, hi: number, d: number) =>
  typeof n === "number" && Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : d;

function cleanVoices(o: { voices?: unknown; voiceURI?: unknown }): Record<string, string> {
  const out: Record<string, string> = {};
  if (o.voices && typeof o.voices === "object") {
    for (const [k, v] of Object.entries(o.voices)) if (/^(\*|[a-z]{2,3})$/.test(k) && typeof v === "string" && v) out[k] = v;
  } else if (typeof o.voiceURI === "string" && o.voiceURI) out["*"] = o.voiceURI;
  return out;
}

export function normalizePrefs(input: unknown): AppPrefs {
  const o = (input && typeof input === "object" ? input : {}) as Partial<AppPrefs> & { voiceURI?: unknown };
  const sorts: LibrarySort[] = ["recent", "added", "title", "author"];
  const flag = (v: unknown, d: boolean) => (typeof v === "boolean" ? v : d);
  const sort = String(o.librarySort) === "newest" ? "added" : (o.librarySort as LibrarySort);
  return {
    voices: cleanVoices(o),
    wordsPerMinute: Math.round(clamp(o.wordsPerMinute, WPM.min, WPM.max, DEFAULT_PREFS.wordsPerMinute)),
    pitch: clamp(o.pitch, 0.5, 2, DEFAULT_PREFS.pitch),
    equations: o.equations === "skip" ? "skip" : "say",
    shortcuts: flag(o.shortcuts, true),
    librarySort: sorts.includes(sort) ? sort : DEFAULT_PREFS.librarySort,
    libraryView: o.libraryView === "list" ? "list" : "covers",
    keepDocuments: flag(o.keepDocuments, true),
  };
}

export const prefsStore = createStoredValue<AppPrefs>({
  key: "np.app.prefs.v1",
  area: "local",
  fallback: DEFAULT_PREFS,
  parse: (raw) => normalizePrefs(JSON.parse(raw)),
});

export const usePrefs = () => useStored(prefsStore);

export function setPrefs(patch: Partial<AppPrefs>) {
  prefsStore.set(normalizePrefs({ ...prefsStore.get(), ...patch }));
}
