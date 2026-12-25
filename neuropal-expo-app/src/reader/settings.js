// How the page looks (docs/READER-UX.md, "Display options"): the shared shape
// (normalizeReaderSettings), kept with the reader's other things. The voice, its
// speed and equations are the app's settings: the reader and Settings share them.
import { normalizeReaderSettings, PAGE_COLOURS, pageWarmth, READER_DEFAULTS } from "../reader-core/index";
import { appStore } from "../store";
import { setReader } from "../store/slices/readerSlice";

/** What the app before the shared reader kept: its own names, in the `ui` part. */
function fromOld(ui) {
  const font = { inter: "inter", atkinson: "atkinson", dyslexic: "dyslexic", lora: "serif", fraunces: "serif" }[ui.readerFont];
  return normalizeReaderSettings({
    font: font === "inter" ? "skin" : font,
    size: ui.fontSize,
    lineHeight: ui.lineSpacing,
    margins: ui.readerMargin <= 16 ? "narrow" : ui.readerMargin >= 36 ? "wide" : "normal",
  });
}

let last = [null, null];
export function readerSettings(state = appStore.getState()) {
  const { settings } = state.reader;
  const from = settings ?? state.ui;
  if (last[0] !== from) last = [from, settings ? normalizeReaderSettings(settings) : fromOld(state.ui)];
  return last[1];
}

export const changeSettings = (patch) => appStore.dispatch(setReader({ settings: normalizeReaderSettings({ ...readerSettings(), ...patch }) }));
export const resetSettings = () => changeSettings(READER_DEFAULTS);

// ---- the type the page is set in ---------------------------------------------------

/** `family`: in the page. `face`: the same letters in the app, for the list. */
export const READER_FONTS = [
  { id: "skin", label: "The skin’s own" },
  { id: "book", label: "The book’s own" },
  { id: "atkinson", label: "Atkinson Hyperlegible", family: '"NP Atkinson", system-ui, sans-serif', css: () => require("../reader-core/assets/font-atkinson").FONT_CSS },
  { id: "inter", label: "Inter", family: '"NP Inter", system-ui, sans-serif', css: () => require("../reader-core/assets/font-inter").FONT_CSS },
  { id: "serif", label: "Lora", family: '"NP Lora", Georgia, serif', css: () => require("../reader-core/assets/font-serif").FONT_CSS },
  { id: "mono", label: "Hyperlegible Mono", family: '"NP Mono", ui-monospace, monospace', css: () => require("../reader-core/assets/font-mono").FONT_CSS },
  { id: "dyslexic", label: "OpenDyslexic", family: '"NP OpenDyslexic", system-ui, sans-serif', css: () => require("../reader-core/assets/font-dyslexic").FONT_CSS },
];

/** The font for a setting; "skin" is the skin's body face, "book" sends none (EPUB only). */
export function fontFor(settings, skin, epub) {
  if (settings.font === "book" && epub) return { family: null, css: () => "" };
  const id = settings.font === "skin" || settings.font === "book" ? (skin === "classic" ? "inter" : "atkinson") : settings.font;
  return READER_FONTS.find((f) => f.id === id);
}

// ---- its colours ---------------------------------------------------------------------

/** The page's colours for a setting in this skin. The desk is what shows around the card. */
export function pageLook(settings, palette, { fontFamily = null, reduceMotion = false, now = new Date() } = {}) {
  const c = PAGE_COLOURS.find((x) => x.name === settings.page);
  const own = c?.background ? c : null;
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
    warmth: pageWarmth(settings.warmth, now.getHours() * 60 + now.getMinutes()),
    fontFamily,
    reduceMotion,
  };
}
