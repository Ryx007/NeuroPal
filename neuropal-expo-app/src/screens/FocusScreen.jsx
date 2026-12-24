import { useEffect, useState } from "react";
import { Text, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { AlarmLine } from "../components/home/Tiles";
import { Button, IconButton, Rows, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import { askForAlarms } from "../services/alarms";
import { blocksToday, focusLeft, pausePhase, resetFocus, setDurations, startPhase } from "../store/slices/focusSlice";
import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";

const two = (n) => String(n).padStart(2, "0");

// The focus timer: one block, one break. Pausing keeps what is left; its end
// rings with the screen off.
export function FocusScreen() {
  const palette = usePalette();
  const dispatch = useDispatch();
  const { width, short } = useLayout();
  const focus = useSelector((s) => s.focus);
  const [now, setNow] = useState(() => Date.now());

  useEffect(() => {
    setNow(Date.now());
    if (!focus.running) return undefined;
    const t = setInterval(() => setNow(Date.now()), 500);
    return () => clearInterval(t);
  }, [focus.running, focus.endsAt]);

  const left = Math.round(focusLeft(focus, now) / 1000);
  const minutes = Math.floor(left / 60);
  const work = focus.phase === "work";
  const paused = !focus.running && focus.leftMs != null;
  const blocks = blocksToday(focus);
  const start = () => {
    dispatch(startPhase({ endsAt: Date.now() + focusLeft(focus) }));
    askForAlarms();
  };

  return (
    <Screen title="Focus timer" back width={560}>
      <View style={{ alignItems: "center", paddingTop: short ? 8 : 40 }}>
        <T as="body" tone="dim">
          {work ? (paused ? "Paused" : "Focus") : paused ? "Break, paused" : "Break"}
        </T>
        <Text
          accessibilityRole="timer"
          accessibilityLabel={`${minutes} minutes ${left % 60} seconds left`}
          maxFontSizeMultiplier={1.4}
          adjustsFontSizeToFit
          numberOfLines={1}
          style={{ marginVertical: short ? 4 : 16, color: palette.onSurface, fontFamily: palette.fonts.mono, fontSize: Math.min(88, width / 4.4), fontVariant: ["tabular-nums"] }}
        >
          {`${two(minutes)}:${two(left % 60)}`}
        </Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", justifyContent: "center", gap: 12 }}>
          {focus.running ? <Button icon="pause" label="Pause" onPress={() => dispatch(pausePhase())} /> : <Button icon="play-arrow" label={paused ? "Go on" : work ? "Start" : "Start the break"} onPress={start} />}
          {focus.running || paused || !work ? <Button kind="quiet" label={work ? "Start over" : "Skip the break"} onPress={() => dispatch(resetFocus())} /> : null}
        </View>
        <T as="note" style={{ marginTop: 20 }}>
          {blocks ? `${blocks} ${blocks === 1 ? "block" : "blocks"} done today` : " "}
        </T>
      </View>
      <AlarmLine />
      <Rows style={{ marginTop: 24 }}>
        <Length label="Focus" value={focus.workMin} disabled={focus.running} onChange={(workMin) => dispatch(setDurations({ workMin }))} />
        <Length label="Break" value={focus.breakMin} disabled={focus.running} onChange={(breakMin) => dispatch(setDurations({ breakMin }))} />
      </Rows>
    </Screen>
  );
}

function Length({ label, value, disabled, onChange }) {
  // 1 to 5 minutes one by one, then in fives.
  const step = (d) => onChange(d > 0 ? (value < 5 ? value + 1 : value + 5 - (value % 5)) : value <= 5 ? Math.max(1, value - 1) : value - (value % 5 || 5));
  return (
    <View style={{ flexDirection: "row", alignItems: "center", minHeight: 64, opacity: disabled ? 0.5 : 1 }}>
      <T as="body" style={{ flex: 1 }}>
        {label}
      </T>
      <IconButton icon="remove" label={`${label}: shorter`} disabled={disabled || value <= 1} onPress={() => step(-1)} />
      <T as="strong" accessibilityLiveRegion="polite" style={{ minWidth: 72, textAlign: "center" }}>{`${value} min`}</T>
      <IconButton icon="add" label={`${label}: longer`} disabled={disabled || value >= 600} onPress={() => step(1)} />
    </View>
  );
}
