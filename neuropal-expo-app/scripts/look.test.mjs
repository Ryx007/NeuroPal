// The colours as the screens use them, over every look the app offers: WCAG AA
// for text (4.5:1), and 3:1 for the lines that show where a control is.
import assert from "node:assert/strict";
import { test } from "node:test";

import "./stubs.mjs";

const { CLASSIC_ACCENT_NAMES, CLASSIC_THEME_NAMES, SIGNAL_ACCENTS, SIGNAL_OPTIONS, SIGNAL_PRESETS, resolveClassicPalette, resolveSignalPalette } = await import("../src/theme/tokens/index.js");
const { contrast } = await import("../src/utils/ink.js");

const looks = [];
for (const theme of CLASSIC_THEME_NAMES) for (const accent of CLASSIC_ACCENT_NAMES) looks.push([`Classic ${theme} ${accent}`, resolveClassicPalette({ theme, accent })]);
for (const [name, signal] of Object.entries(SIGNAL_PRESETS)) looks.push([`Signal ${name}`, resolveSignalPalette(signal)]);
for (const base of SIGNAL_OPTIONS.base) for (const { hex } of SIGNAL_ACCENTS) looks.push([`Signal ${base} ${hex}`, resolveSignalPalette({ ...SIGNAL_PRESETS.Signal, base, acc: hex })]);

const PAGES = ["surface", "surfaceContainer", "surfaceLowest"]; // the page; a panel, a sheet, a message; a field
const PAIRS = [
  ...PAGES.flatMap((bg) => ["onSurface", "onSurfaceVariant"].map((ink) => [ink, bg, 4.5])),
  ...["surface", "surfaceContainer"].flatMap((bg) => ["accentText", "error", "calm"].map((ink) => [ink, bg, 4.5])),
  ["accentInk", "accentFill", 4.5],
  ["calmInk", "calm", 4.5],
  ["selectedInk", "selected", 4.5],
  ["control", "surface", 3],
  ["control", "surfaceContainer", 3],
  ["selectedLine", "surface", 3], // also the switch's knob on its track
  ["selectedLine", "surfaceContainer", 3],
];

test("every text and every control can be made out in every look", () => {
  const weak = [];
  for (const [name, palette] of looks) {
    for (const [ink, bg, least] of PAIRS) {
      const c = contrast(palette[ink], palette[bg]);
      if (!(c >= least)) weak.push(`${name}: ${ink} on ${bg} ${c.toFixed(2)}`);
    }
  }
  assert.deepEqual(weak, []);
});
