import Slider from "@react-native-community/slider";
import { useEffect, useRef, useState } from "react";
import { Platform, Pressable, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { Card, Cards } from "../components/LookCards";
import { Button, Choices, Field, IconButton, Panel, Section, T, Toggle, spacePress, withAlpha } from "../components/primitives";
import { Screen } from "../components/Screen";
import Toast from "../components/toast";
import { applyAppearance, selectAppearance } from "../store/appearance";
import { setReduceMotion } from "../store/slices/uiSlice";
import { ThemeOverride, usePalette } from "../theme/ThemeProvider";
import { CLASSIC_ACCENT_NAMES, CLASSIC_THEME_NAMES, SIGNAL_ACCENTS, SIGNAL_OPTIONS, SIGNAL_PRESETS, accentName, diffAppearance, hslToHex, hueOf, interpretAppearance, matchPreset, resolveClassicPalette } from "../theme/tokens";

// How the app looks: the skin and its presets as small live previews, colours as
// named swatches, the finer settings of Signal below. A tap applies at once and
// can be taken back. What Pal reads out of a sentence is shown first: the whole
// page wears it until it is applied.

const cap = (s) => String(s).charAt(0).toUpperCase() + String(s).slice(1);
const FINE = [
  ["base", "Base"],
  ["motion", "Motion"],
  ["field", "Strip on Home"],
  ["brutality", "Edges"],
  ["corners", "Corners"],
  ["texture", "Texture"],
  ["type", "Headings"],
];
const NAMES = { brutality: ["Thin", "Fine", "Bold", "Heavy"] };

export function LookScreen() {
  const current = useSelector(selectAppearance);
  const [preview, setPreview] = useState(null); // { next, said } from Pal, or a hue being dragged
  return (
    <ThemeOverride appearance={preview?.next || current}>
      <Look current={current} preview={preview} setPreview={setPreview} />
    </ThemeOverride>
  );
}

function Look({ current, preview, setPreview }) {
  const dispatch = useDispatch();
  const [past, setPast] = useState([]);
  const lessMotion = useSelector((s) => s.ui.reduceMotion);
  const latest = useRef(current);
  latest.current = current;
  const { signal, classic, skin } = current;

  const apply = (next) => {
    const { skin: s, classic: c, signal: g } = latest.current;
    setPast((p) => [...p, { skin: s, classic: c, signal: g }].slice(-20));
    setPreview(null);
    dispatch(applyAppearance({ ...latest.current, ...next }));
  };
  const undo = () => {
    setPreview(null);
    dispatch(applyAppearance({ ...latest.current, ...past.at(-1) }));
    setPast((p) => p.slice(0, -1));
  };

  return (
    <Screen title="Look" back width={960} actions={<IconButton icon="undo" label="Undo the last change" disabled={!past.length} onPress={undo} />}>
      <Section first>
        <Cards label="Skin">
          {["signal", "classic"].map((id) => (
            <Card key={id} name={cap(id)} on={skin === id} appearance={{ ...current, skin: id }} onPress={() => skin !== id && apply({ skin: id })} />
          ))}
        </Cards>
      </Section>

      {skin === "signal" ? (
        <>
          <Section title="Start from">
            <Cards label="Presets">
              {Object.entries(SIGNAL_PRESETS).map(([name, s]) => (
                <Card key={name} name={name} on={matchPreset(signal) === name} appearance={{ ...current, signal: s }} onPress={() => apply({ signal: { ...s } })} />
              ))}
            </Cards>
          </Section>
          <Section title="Colour">
            <Swatches value={signal.acc.toUpperCase()} colours={SIGNAL_ACCENTS.map((a) => ({ name: a.name, hex: a.hex }))} onPick={(acc) => apply({ signal: { ...signal, acc } })} />
            <Hue value={signal.acc} onPreview={(acc) => setPreview({ next: { ...current, signal: { ...signal, acc } } })} onPick={(acc) => apply({ signal: { ...signal, acc } })} />
          </Section>
          <Section title="Finer">
            <View style={{ gap: 20 }}>
              {FINE.map(([key, label]) => (
                <Choices key={key} label={label} value={signal[key]} options={SIGNAL_OPTIONS[key].map((v) => ({ value: v, label: NAMES[key]?.[v] || String(v), accessibilityLabel: `${label}: ${NAMES[key]?.[v] || v}` }))} onChange={(v) => apply({ signal: { ...signal, [key]: v } })} />
              ))}
            </View>
          </Section>
        </>
      ) : (
        <>
          <Section title="Light">
            <Cards label="Light">
              {CLASSIC_THEME_NAMES.map((theme) => (
                <Card key={theme} name={theme === "contrast" ? "High contrast" : cap(theme)} on={classic.theme === theme} appearance={{ ...current, classic: { ...classic, theme } }} onPress={() => apply({ classic: { ...classic, theme } })} />
              ))}
            </Cards>
          </Section>
          {classic.theme === "contrast" ? null : (
            <Section title="Colour">
              <Swatches value={classic.accent} colours={CLASSIC_ACCENT_NAMES.map((a) => ({ name: cap(a), id: a, hex: resolveClassicPalette({ theme: classic.theme, accent: a }).accentFill }))} onPick={(accent) => apply({ classic: { ...classic, accent } })} />
            </Section>
          )}
        </>
      )}

      <Section title="Or say it">
        <AskPal current={current} preview={preview} setPreview={setPreview} onApply={(next) => apply({ skin: next.skin, classic: next.classic, signal: next.signal })} />
      </Section>
      <Section>
        <Toggle title="Less motion" note="Nothing slides, breathes or drifts, in either skin." value={lessMotion} onChange={(v) => dispatch(setReduceMotion(v))} />
      </Section>
    </Screen>
  );
}

function Swatches({ value, colours, onPick }) {
  const palette = usePalette();
  return (
    <View accessibilityRole="radiogroup" aria-label="Colour" style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
      {colours.map((c) => {
        const key = c.id || c.hex;
        const on = key === value;
        return (
          <Pressable key={key} onPress={() => onPick(key)} onKeyDown={spacePress(() => onPick(key))} accessibilityRole="radio" accessibilityState={{ checked: on }} aria-checked={on} accessibilityLabel={c.name} style={{ width: 76, alignItems: "center", gap: 6, paddingVertical: 4 }}>
            <View style={{ width: 48, height: 48, borderRadius: 24, alignItems: "center", justifyContent: "center", borderWidth: 3, borderColor: on ? palette.onSurface : "transparent" }}>
              <View style={{ width: 38, height: 38, borderRadius: 19, backgroundColor: c.hex, borderWidth: 1, borderColor: withAlpha(palette.onSurface, 0.35) }} />
            </View>
            <T as="note" style={{ textAlign: "center", color: palette.onSurface }}>
              {on ? `✓ ${c.name}` : c.name}
            </T>
          </Pressable>
        );
      })}
    </View>
  );
}

function Hue({ value, onPreview, onPick }) {
  const palette = usePalette();
  const timer = useRef(null);
  useEffect(() => () => clearTimeout(timer.current), []);
  const colour = (h) => hslToHex(h, 1, 0.56);
  return (
    <View style={{ marginTop: 12 }}>
      <T as="note">{`Any colour: ${accentName(value)}`}</T>
      <Slider
        accessibilityLabel="Any colour, by hue"
        {...(Platform.OS === "web" ? { "aria-valuemin": 0, "aria-valuemax": 359, "aria-valuenow": hueOf(value) } : null)}
        style={{ height: 48 }}
        minimumValue={0}
        maximumValue={359}
        step={1}
        value={hueOf(value)}
        minimumTrackTintColor={palette.selectedLine}
        maximumTrackTintColor={withAlpha(palette.outline, 0.6)}
        thumbTintColor={palette.accentFill}
        onValueChange={(h) => {
          onPreview(colour(h));
          // Screen readers move a slider without ever letting go of it.
          clearTimeout(timer.current);
          timer.current = setTimeout(() => onPick(colour(h)), 900);
        }}
        onSlidingComplete={(h) => {
          clearTimeout(timer.current);
          onPick(colour(h));
        }}
      />
    </View>
  );
}

function AskPal({ current, preview, setPreview, onApply }) {
  const [text, setText] = useState("");
  const [error, setError] = useState(null);
  const ask = () => {
    if (!text.trim()) return;
    const r = interpretAppearance(text, current);
    if (r.error) {
      setError(r.error);
      return;
    }
    const rows = diffAppearance(current, r.next);
    setError(rows.length ? null : "That’s how it looks already.");
    if (rows.length) setPreview({ next: r.next, rows });
  };
  return (
    <View style={{ gap: 16 }}>
      <Field
        label="How should it look?"
        hideLabel
        value={text}
        onChangeText={(t) => {
          setText(t);
          setError(null);
        }}
        onSubmitEditing={ask}
        maxLength={200}
        returnKeyType="go"
        placeholder="Calmer, more contrast, try orange"
        error={error}
        trailing={<IconButton icon="arrow-forward" label="Show it" disabled={!text.trim()} onPress={ask} />}
      />
      {preview?.rows ? (
        <Panel>
          <T as="strong" accessibilityLiveRegion="polite">
            This page shows it now:
          </T>
          {preview.rows.map((r) => (
            <T key={r.k} as="body" tone="dim">{`${r.k}: ${r.from} to ${r.to}`}</T>
          ))}
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
            <Button
              label="Keep it"
              onPress={() => {
                onApply(preview.next);
                setText("");
                Toast.show({ type: "success", text1: "Kept. Undo is at the top." });
              }}
            />
            <Button kind="quiet" label="Go back" onPress={() => setPreview(null)} />
          </View>
        </Panel>
      ) : null}
    </View>
  );
}
