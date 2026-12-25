import { useState } from "react";
import { Platform, Pressable, Text, View } from "react-native";

import { PAGE_COLOURS, READER_DEFAULTS, READER_OPTIONS } from "../../reader-core/index";
import { hasBrightness } from "../../reader/device";
import { changeSettings, READER_FONTS } from "../../reader/settings";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { Button, Choices, spacePress, T, Toggle, withAlpha } from "../primitives";
import { Slider, Stepper, Tabs } from "./controls";
import { useReader, useReading, useSettings } from "./useReader";

// Display options. Every change shows on the page at once.

const TABS = [
  { id: "text", label: "Text" },
  { id: "light", label: "Light" },
  { id: "focus", label: "Focus" },
];
let lastTab = "text"; // the one that was open last, while the app runs

const options = (list) => list.map(([value, label]) => ({ value, label }));
const ALIGN = options([["left", "Left"], ["justify", "Justified"]]);
const MARGINS = options([["narrow", "Narrow"], ["normal", "Normal"], ["wide", "Wide"]]);
const LAYOUT = options([["auto", "Auto"], ["one", "One page"], ["two", "Two pages"], ["scroll", "Scroll"]]);
const WARMTH = options([["off", "Off"], ["evening", "In the evening"], ["always", "Always"]]);
const HIGHLIGHT = options([["word", "Word"], ["sentence", "Sentence"], ["both", "Both"], ["none", "None"]]);
const TURN = options([["slide", "Slide"], ["fade", "Fade"], ["none", "None"]]);

export function DisplayPanel() {
  const [tab, setTab] = useState(lastTab);
  const [before, setBefore] = useState(null);
  const s = useSettings();
  const Part = { text: TextOptions, light: LightOptions, focus: FocusOptions }[tab];
  return (
    <View>
      <Tabs label="Display options" tabs={TABS} value={tab} onChange={(t) => setTab((lastTab = t))} />
      <View style={{ gap: 20 }}>
        <Part s={s} />
        <Button
          kind="plain"
          icon={before ? "undo" : null}
          label={before ? "Undo the reset" : "Reset"}
          onPress={() => {
            changeSettings(before ?? READER_DEFAULTS);
            setBefore(before ? null : s);
          }}
        />
      </View>
    </View>
  );
}

// The same letters as on the page, as far as the app has them itself.
const FACES = { atkinson: "AtkinsonHyperlegible_400Regular", inter: "Inter_400Regular", serif: "Lora_400Regular", mono: "AtkinsonMono_400" };

function TextOptions({ s }) {
  const palette = usePalette();
  const { skin } = useTheme();
  const epub = useReading((x) => x.book?.kind === "epub");
  const { size, lineHeight, letterSpacing } = READER_OPTIONS;
  const own = skin === "classic" ? "inter" : "atkinson"; // the skin's body face
  const fonts = READER_FONTS.filter((f) => (f.id === "book" ? epub : f.id !== own));
  return (
    <>
      <Stepper label="Text size" value={s.size} {...size} onChange={(v) => changeSettings({ size: v })} slider />
      <View>
        <T as="label" style={{ marginBottom: 8 }}>
          Font
        </T>
        <View accessibilityRole="radiogroup" aria-label="Font" style={{ flexDirection: "row", flexWrap: "wrap", gap: 8 }}>
          {fonts.map((f) => {
            const on = s.font === f.id || (f.id === "skin" && (s.font === own || (s.font === "book" && !epub)));
            const id = f.id === "skin" ? own : f.id;
            const pick = () => changeSettings({ font: f.id });
            return (
              <Pressable
                key={f.id}
                onPress={pick}
                onKeyDown={spacePress(pick)}
                accessibilityRole="radio"
                accessibilityState={{ checked: on }}
                aria-checked={on}
                style={{ minHeight: 48, justifyContent: "center", paddingHorizontal: 16, borderRadius: palette.skin === "signal" ? palette.shape.radiusControl : 24, borderWidth: 1.5, borderColor: on ? palette.selectedLine : palette.control, backgroundColor: on ? palette.selected : "transparent" }}
              >
                <Text style={{ color: on ? palette.selectedInk : palette.onSurface, fontFamily: FACES[id] || palette.fonts.body, fontSize: 16, lineHeight: 22 }}>{READER_FONTS.find((x) => x.id === id).label}</Text>
              </Pressable>
            );
          })}
        </View>
      </View>
      <Stepper label="Line spacing" value={s.lineHeight} {...lineHeight} show={(v) => v.toFixed(1)} onChange={(v) => changeSettings({ lineHeight: v })} />
      <Stepper label="Letter spacing" value={s.letterSpacing} {...letterSpacing} show={(v) => (v === 0 ? "Normal" : `+${Math.round(v * 100)} %`)} onChange={(v) => changeSettings({ letterSpacing: v })} />
      <Choices label="Align" value={s.align} options={ALIGN} onChange={(align) => changeSettings({ align })} />
      <Choices label="Margins" value={s.margins} options={MARGINS} onChange={(margins) => changeSettings({ margins })} />
      <Choices label="Layout" value={s.layout} options={LAYOUT} onChange={(layout) => changeSettings({ layout })} />
    </>
  );
}

function LightOptions({ s }) {
  const r = useReader();
  const palette = usePalette();
  const brightness = useReading((x) => x.brightness);
  const percent = brightness === null ? "The phone’s own" : `${Math.round(brightness * 100)} %`;
  return (
    <>
      {hasBrightness ? (
        <View>
          <View style={{ flexDirection: "row", alignItems: "center", minHeight: 48 }}>
            <T as="label" style={{ flex: 1 }}>{`Brightness: ${percent}`}</T>
            {brightness === null ? null : <Button kind="plain" label="The phone’s own" onPress={() => r.setBrightness(null)} />}
          </View>
          <Slider label="Brightness" value={brightness ?? 0.5} min={0.01} max={1} step={(v, n) => v + n * 0.05} valueText={percent} onSlide={(v) => r.setBrightness(v)} onDone={(v) => r.setBrightness(v)} />
        </View>
      ) : null}
      <View>
        <T as="label" style={{ marginBottom: 8 }}>
          Page colour
        </T>
        <View accessibilityRole="radiogroup" aria-label="Page colour" style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
          {PAGE_COLOURS.map((c) => {
            const on = s.page === c.name;
            const pick = () => changeSettings({ page: c.name });
            return (
              <Pressable key={c.name} onPress={pick} onKeyDown={spacePress(pick)} accessibilityRole="radio" accessibilityState={{ checked: on }} aria-checked={on} accessibilityLabel={c.label} style={{ width: 84, alignItems: "center", gap: 6 }}>
                <View style={{ width: 84, height: 56, alignItems: "center", justifyContent: "center", borderRadius: 12, borderWidth: on ? 3 : 1, borderColor: on ? palette.selectedLine : withAlpha(palette.outline, 0.8), backgroundColor: c.background ?? palette.surface }}>
                  <Text style={{ color: c.text ?? palette.onSurface, fontFamily: palette.fonts.body, fontSize: 20 }}>Aa</Text>
                </View>
                <T as="note" style={{ textAlign: "center", color: on ? palette.onSurface : palette.onSurfaceVariant, fontFamily: on ? palette.fonts.bodySemi : palette.fonts.body }}>
                  {c.label}
                </T>
              </Pressable>
            );
          })}
        </View>
      </View>
      <View>
        <Choices label="Night warmth" value={s.warmth} options={WARMTH} onChange={(warmth) => changeSettings({ warmth })} />
        <T as="note" style={{ marginTop: 8 }}>
          Takes the blue out of the page. In the evening it comes slowly, from half past six to ten.
        </T>
      </View>
    </>
  );
}

function FocusOptions({ s }) {
  const chapters = useReading((x) => x.book?.hasChapters ?? true);
  const status = options([["page", "Page"], ...(chapters ? [["chapter", "Left in chapter"]] : []), ["book", "Left in book"], ["percent", "Percent"], ["none", "Nothing"]]);
  return (
    <>
      <Choices label="Highlight while listening" value={s.highlight} options={HIGHLIGHT} onChange={(highlight) => changeSettings({ highlight })} />
      <View>
        <Toggle title="Reading ruler" note="Keeps one line clear and dims the rest. A finger moves it." value={s.ruler} onChange={(ruler) => changeSettings({ ruler })} />
        <Toggle title="Turn the pages with the voice" value={s.follow} onChange={(follow) => changeSettings({ follow })} />
        {Platform.OS === "android" ? <Toggle title="Turn pages with the volume keys" note="While nothing is being read aloud." value={s.volumeKeys} onChange={(volumeKeys) => changeSettings({ volumeKeys })} /> : null}
      </View>
      <Choices label="Page animation" value={s.turn} options={TURN} onChange={(turn) => changeSettings({ turn })} />
      <Choices label="The line under the page" value={s.status} options={status} onChange={(v) => changeSettings({ status: v })} />
    </>
  );
}
