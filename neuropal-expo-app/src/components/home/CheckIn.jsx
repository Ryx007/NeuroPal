import { useState } from "react";
import { Pressable, Text, View } from "react-native";
import { useDispatch } from "react-redux";

import { announce } from "../../services/announce";
import { recordCheckin, setNervousState } from "../../store/slices/homeSlice";
import { usePalette } from "../../theme/ThemeProvider";
import { when } from "../../utils/time";
import { openCalm } from "../calm/calm";
import { Button, T, spacePress, withAlpha } from "../primitives";
import { StateGlyph } from "./StateGlyph";
import { StateSlider } from "./StateSlider";
import { STATE_REGIONS, middleOfState, stateTint } from "./stateScale";

const regionOfState = (state) => STATE_REGIONS.find((r) => r.id === state);

/** Records a check-in the way every part of the app expects it. */
export function useCheckIn() {
  const dispatch = useDispatch();
  return (state, level = middleOfState(state)) => {
    dispatch(recordCheckin({ state, level }));
    dispatch(setNervousState(state));
  };
}

/** The three words, each with its shape: one tap checks in. */
export function StateWords({ value, onPick }) {
  const palette = usePalette();
  return (
    <View accessibilityRole="radiogroup" aria-label="How are you right now?" style={{ flexDirection: "row", flexWrap: "wrap", gap: 8 }}>
      {STATE_REGIONS.map((r) => {
        const on = r.id === value;
        const ink = on ? palette.selectedInk : palette.onSurface;
        return (
          <Pressable
            key={r.id}
            onPress={() => onPick(r.id)}
            onKeyDown={spacePress(() => onPick(r.id))}
            accessibilityRole="radio"
            accessibilityState={{ checked: on }}
            aria-checked={on}
            accessibilityLabel={r.word}
            style={({ pressed }) => ({
              flexGrow: 1,
              minHeight: 48,
              flexDirection: "row",
              alignItems: "center",
              justifyContent: "center",
              gap: 8,
              paddingHorizontal: 10,
              borderRadius: palette.skin === "signal" ? palette.shape.radiusControl : 24,
              borderWidth: 1.5,
              borderColor: on ? stateTint(palette, r.id) : withAlpha(palette.outline, 0.7),
              backgroundColor: on ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent",
            })}
          >
            <StateGlyph shape={r.shape} color={stateTint(palette, r.id)} />
            <Text style={{ color: ink, fontFamily: palette.fonts.bodySemi, fontSize: 15, lineHeight: 21 }}>{r.word}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

/**
 * How are you right now? One control: the slider with its three words. Once
 * answered it folds to one line until it is changed or the next day begins.
 * `today`: services/today.js checkinToday().
 */
export function CheckIn({ size, today, level }) {
  const palette = usePalette();
  const checkIn = useCheckIn();
  const [open, setOpen] = useState(false);
  const region = today ? regionOfState(today.state) : null;
  const red = today?.state === "red";

  // A tap or a drag into Overwhelmed opens the steps at once. Keys and screen
  // readers only pass through on the way, so there the button says it (WCAG 3.2.2).
  const commit = (state, value, how) => {
    checkIn(state, value);
    if (how?.viaSteps) {
      if (state === "red" && !red) announce("Overwhelmed. The calming steps are one tap away.");
      return;
    }
    setOpen(false);
    if (state === "red" && !red) openCalm();
  };

  if (region && !open) {
    return (
      <View style={{ gap: 12 }}>
        <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
          <StateGlyph shape={region.shape} color={stateTint(palette, region.id)} size={16} />
          <T as="body" style={{ flexShrink: 1 }}>{`${region.word} since ${when(today.since)}`}</T>
          <Button kind="plain" label="Change" accessibilityLabel="Change how you are" onPress={() => setOpen(true)} />
        </View>
        {red ? <Button tone="calm" icon="spa" label="Open the calming steps" onPress={() => openCalm()} /> : null}
      </View>
    );
  }
  return (
    <View>
      <T as="section">How are you right now?</T>
      {size === "S" ? null : <StateSlider style={{ marginTop: 12 }} nervous={today?.state} level={level} onCommit={commit} />}
      <View style={{ marginTop: size === "S" ? 12 : 4 }}>
        <StateWords value={today?.state} onPick={(state) => commit(state, middleOfState(state))} />
      </View>
      {red ? <Button tone="calm" icon="spa" label="Open the calming steps" onPress={() => openCalm()} style={{ marginTop: 16 }} /> : null}
    </View>
  );
}
