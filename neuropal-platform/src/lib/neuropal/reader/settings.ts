// How the reader looks and behaves on this device: one key, the shared
// shape (normalizeReaderSettings). The voice and its speed are app
// preferences (prefs.ts): Settings, Pal and the reader share those.
import { createStoredValue, readRaw, useStored, writeRaw } from "@/lib/store";
import { withBase } from "@/lib/basePath";
import type { Palette } from "@/lib/appearance";
import { normalizeReaderSettings, PAGE_COLOURS, pageWarmth, READER_DEFAULTS, type ReaderSettings } from "./core";

const KEY = "np.app.reader.v1";
const OLD_KEY = "np.app.prefs.v1";

/** What the web app kept before the shared reader (font as a CSS list, the rest under reader… names). */
function fromOldPrefs(raw: string): ReaderSettings {
  const o = JSON.parse(raw) as Record<string, unknown>;
  const family = String(o.readerFont ?? "");
  const font = /atkinson-mono/i.test(family)
    ? "mono"
    : /atkinson/i.test(family)
      ? "atkinson"
      : /inter/i.test(family)
        ? "inter"
        : /georgia|serif;?$/i.test(family) && !/sans-serif/i.test(family)
          ? "serif"
          : /dyslexic/i.test(family)
            ? "dyslexic"
            : "skin";
  return normalizeReaderSettings({
    font,
    size: o.readerFontSize,
    lineHeight: o.readerLineHeight,
    page: o.readerBackground,
    follow: o.followAlong,
  });
}

if (typeof window !== "undefined" && readRaw("local", KEY) === null) {
  const old = readRaw("local", OLD_KEY);
  if (old) {
    try {
      writeRaw("local", KEY, JSON.stringify(fromOldPrefs(old)));
    } catch {
      /* unreadable: start from the defaults */
    }
  }
}

export const readerSettingsStore = createStoredValue<ReaderSettings>({
  key: KEY,
  area: "local",
  fallback: READER_DEFAULTS,
  parse: (raw) => normalizeReaderSettings(JSON.parse(raw)),
});

export const useReaderSettings = () => useStored(readerSettingsStore);

export function setReaderSettings(patch: Partial<ReaderSettings>) {
  readerSettingsStore.set(normalizeReaderSettings({ ...readerSettingsStore.get(), ...patch }));
}

// ---- the type the page is set in -------------------------------------------------

type FontFile = "atkinson" | "inter" | "serif" | "mono" | "dyslexic";

export const READER_FONTS: { id: ReaderSettings["font"]; label: string; file: FontFile | null; family: string | null }[] = [
  { id: "skin", label: "The skin’s own", file: null, family: null },
  { id: "book", label: "The book’s own", file: null, family: null },
  { id: "atkinson", label: "Atkinson Hyperlegible", file: "atkinson", family: '"NP Atkinson", system-ui, sans-serif' },
  { id: "inter", label: "Inter", file: "inter", family: '"NP Inter", system-ui, sans-serif' },
  { id: "serif", label: "Lora", file: "serif", family: '"NP Lora", Georgia, serif' },
  { id: "mono", label: "Hyperlegible Mono", file: "mono", family: '"NP Mono", ui-monospace, monospace' },
  { id: "dyslexic", label: "OpenDyslexic", file: "dyslexic", family: '"NP OpenDyslexic", system-ui, sans-serif' },
];

/** The font file and family for a setting; "skin" is the skin's body face, "book" sends none (EPUB only). */
export function fontFor(settings: ReaderSettings, skin: string, epub: boolean): { file: FontFile | null; family: string | null } {
  if (settings.font === "book" && epub) return { file: null, family: null };
  const id = settings.font === "skin" || settings.font === "book" ? (skin === "classic" ? "inter" : "atkinson") : settings.font;
  const f = READER_FONTS.find((x) => x.id === id);
  return { file: f?.file ?? null, family: f?.family ?? null };
}

const fontText = new Map<string, Promise<string>>();

/** The style sheet of a reading font: @font-face with the font inside, for the chapter's own page. */
export function fontCss(file: FontFile): Promise<string> {
  let p = fontText.get(file);
  if (!p) {
    p = fetch(withBase(`/reader/font-${file}.css`)).then((r) => (r.ok ? r.text() : Promise.reject(new Error(String(r.status)))));
    p.catch(() => fontText.delete(file)); // offline: the next look asks again
    fontText.set(file, p);
  }
  return p;
}

// ---- its colours -----------------------------------------------------------------

export interface PageLook {
  colours: { background: string; text: string; dim: string; link: string; accent: string; accentInk: string; desk: string };
  dark: boolean;
  warmth: number;
  fontFamily: string | null;
  reduceMotion: boolean;
}

/** The page's colours for a setting in this skin. The desk is what shows around the card. */
export function pageLook(settings: ReaderSettings, palette: Palette, opts: { fontFamily: string | null; reduceMotion: boolean; now: Date }): PageLook {
  const c = PAGE_COLOURS.find((x) => x.name === settings.page);
  const own = c && c.background && c.text && c.dim ? { background: c.background, text: c.text, dim: c.dim } : null;
  return {
    colours: {
      background: own?.background ?? palette.surface,
      text: own?.text ?? palette.onSurface,
      dim: own?.dim ?? palette.onSurfaceVariant,
      link: own?.text ?? palette.accentText,
      accent: palette.accentFill,
      accentInk: palette.accentInk,
      desk: palette.surfaceHigh,
    },
    dark: c?.dark ?? palette.dark,
    warmth: pageWarmth(settings.warmth, opts.now.getHours() * 60 + opts.now.getMinutes()),
    fontFamily: opts.fontFamily,
    reduceMotion: opts.reduceMotion,
  };
}
