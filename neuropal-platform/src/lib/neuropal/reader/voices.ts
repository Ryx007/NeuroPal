"use client";
// The browser's speech voices, as a React hook, and which one reads a text.
// Browsers fill the list late (Chrome after `voiceschanged`), so this
// subscribes instead of reading once.
import { useSyncExternalStore } from "react";
import { prefsStore, setPrefs } from "../prefs";
import { speechSupported } from "./tts";

const EMPTY: SpeechSynthesisVoice[] = [];
let cache: SpeechSynthesisVoice[] = EMPTY;
const listeners = new Set<() => void>();

function read(): SpeechSynthesisVoice[] {
  try {
    return window.speechSynthesis.getVoices() ?? EMPTY;
  } catch {
    return EMPTY;
  }
}

function refresh() {
  const next = read();
  const same = next.length === cache.length && next.every((v, i) => v.voiceURI === cache[i]?.voiceURI);
  if (same) return;
  cache = next.length ? next : EMPTY;
  listeners.forEach((l) => l());
}

export const voicesStore = {
  subscribe(listener: () => void) {
    listeners.add(listener);
    if (listeners.size === 1 && speechSupported()) {
      window.speechSynthesis.addEventListener?.("voiceschanged", refresh);
      refresh();
    }
    return () => {
      listeners.delete(listener);
      if (listeners.size === 0 && speechSupported()) window.speechSynthesis.removeEventListener?.("voiceschanged", refresh);
    };
  },
  get: () => cache,
};

export function useVoices(): SpeechSynthesisVoice[] {
  return useSyncExternalStore(voicesStore.subscribe, voicesStore.get, () => EMPTY);
}

const base = (lang: string | undefined) => (lang || "").toLowerCase().split(/[-_]/)[0];

const GOOD = /natural|neural|online|enhanced|premium|siri|google/i;

/** Voices for a language first (better-sounding ones on top), then the rest. */
export function groupVoices(voices: SpeechSynthesisVoice[], lang: string) {
  const score = (v: SpeechSynthesisVoice) => (GOOD.test(v.name) ? 2 : 0) + (v.localService ? 1 : 0);
  const sort = (list: SpeechSynthesisVoice[]) => [...list].sort((a, b) => score(b) - score(a) || a.name.localeCompare(b.name));
  const mine = (v: SpeechSynthesisVoice) => base(v.lang) === base(lang);
  return { matching: sort(voices.filter(mine)), others: sort(voices.filter((v) => !mine(v))) };
}

export function voiceLabel(v: SpeechSynthesisVoice): string {
  return `${v.name}${v.lang ? ` (${v.lang})` : ""}${v.localService ? "" : ", online"}`;
}

/** The voice picked for this language, or null: the browser's own for it. */
export function voiceFor(lang: string, picked: Record<string, string>, voices: SpeechSynthesisVoice[]): string | null {
  const own = picked[base(lang)];
  if (own) return own;
  // One picked before voices were kept per language counts where it fits.
  const old = picked["*"];
  return old && base(voices.find((v) => v.voiceURI === old)?.lang) === base(lang) ? old : null;
}

export function pickVoice(lang: string, voiceURI: string | null) {
  const voices = { ...prefsStore.get().voices };
  if (voiceURI) voices[base(lang)] = voiceURI;
  else {
    delete voices[base(lang)];
    delete voices["*"];
  }
  setPrefs({ voices });
}

const NAMES: Record<string, string> = { en: "English", it: "Italian", de: "German", fr: "French", es: "Spanish", pt: "Portuguese", nl: "Dutch", hi: "Hindi", bn: "Bengali", ja: "Japanese", zh: "Chinese", ru: "Russian", ar: "Arabic" };
/** "Italian" */
export function languageName(lang: string): string {
  const code = base(lang);
  try {
    return new Intl.DisplayNames(["en"], { type: "language" }).of(code) || NAMES[code] || code;
  } catch {
    return NAMES[code] || code;
  }
}
