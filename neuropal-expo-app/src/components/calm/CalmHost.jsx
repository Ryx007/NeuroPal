import { activateKeepAwakeAsync, deactivateKeepAwake } from "expo-keep-awake";
import { useEffect, useRef, useState } from "react";
import { Animated, Easing, Modal, Platform, ScrollView, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { announce } from "../../services/announce";
import { useLayout } from "../../theme/layout";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { Button, IconButton, T, withAlpha } from "../primitives";
import { closeCalm, useCalm } from "./calm";
import { HelpLines } from "./HelpLines";

// The calming steps (DBT's TIPP): the body first, one step at a time in large
// type. They need no connection and no sign-in, scroll at any text size, and
// `calm` is the only colour. Talk to someone is always at the top.

const UNSAFE = "Skip this one if you have a heart condition or it doesn’t feel safe. Breathing always works.";
const STEPS = [
  { title: "Temperature", time: "About 1 minute", body: "Splash cold water on your face, or hold something cold to your eyes and cheeks. The cold slows your heart rate down.", note: UNSAFE },
  { title: "Intense movement", time: "About 2 minutes", body: "Move hard for a short burst: jumping jacks, running on the spot, fast stairs. It uses up the extra energy in your body.", note: UNSAFE },
  { title: "Paced breathing", time: "About 4 minutes", body: "Breathe in for 4, hold for 2, breathe out for 6. A longer out-breath tells your body it is safe.", breathe: true },
  { title: "Paired relaxation", time: "About 3 minutes", body: "Tense one group of muscles as hard as you can for 5 seconds, then let go completely. Notice the tension leaving." },
];

export function CalmHost() {
  const { open, page } = useCalm();
  const { motionLevel } = useTheme();
  return (
    <Modal visible={open} animationType={motionLevel === "Still" ? "none" : "fade"} statusBarTranslucent navigationBarTranslucent onRequestClose={closeCalm} aria-label="Calming steps">
      {open ? <Calm key={page} page={page} /> : null}
    </Modal>
  );
}

function Calm({ page }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { edge, short } = useLayout();
  const [step, setStep] = useState(0);
  const [people, setPeople] = useState(page === "people");
  const scroll = useRef(null);
  const current = STEPS[step];
  const last = step === STEPS.length - 1;

  // The steps take minutes without a touch, or with wet hands: the screen stays on.
  useEffect(() => {
    const on = activateKeepAwakeAsync("calm").catch(() => {}); // no way to: they still work
    return () => {
      on.then(() => deactivateKeepAwake("calm")).catch(() => {});
    };
  }, []);

  const go = (to) => {
    setStep(to);
    scroll.current?.scrollTo?.({ y: 0, animated: false });
    // Focus stays on the button; the new step is read out.
    announce(`Step ${to + 1} of ${STEPS.length}. ${STEPS[to].title}. ${STEPS[to].body}`);
  };
  const column = { width: "100%", maxWidth: 600, alignSelf: "center", paddingLeft: Math.max(edge, insets.left), paddingRight: Math.max(edge, insets.right) };

  return (
    <View style={{ flex: 1, backgroundColor: palette.surface, paddingTop: insets.top + (short ? 4 : 8), paddingBottom: insets.bottom + (short ? 4 : 8) }}>
      <View style={[column, { flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 8 }]}>
        <IconButton icon="close" label="Close the calming steps" onPress={closeCalm} style={{ marginLeft: -12 }} />
        <Button
          kind="quiet"
          tone="calm"
          icon={people ? "spa" : "call"}
          label={people ? "The steps" : "Talk to someone"}
          onPress={() => setPeople((v) => !v)}
          style={{ flexShrink: 1 }}
        />
      </View>
      <ScrollView ref={scroll} style={{ flex: 1 }} contentContainerStyle={[column, { flexGrow: 1, justifyContent: short || people ? "flex-start" : "center", paddingVertical: short ? 8 : 24 }]}>
        {people ? (
          <>
            <T as="page" style={{ marginBottom: 16 }}>
              Talk to someone
            </T>
            <HelpLines />
          </>
        ) : (
          <>
            <T as="note">{current.time}</T>
            <T as="page" style={{ marginTop: 4 }}>
              {current.title}
            </T>
            <Text style={{ marginTop: 16, color: palette.onSurface, fontFamily: palette.fonts.body, fontSize: 22, lineHeight: 32 }}>{current.body}</Text>
            {current.breathe ? <Breathing /> : null}
            {current.note ? (
              <T as="body" tone="dim" style={{ marginTop: 20 }}>
                {current.note}
              </T>
            ) : null}
          </>
        )}
      </ScrollView>
      {people ? null : (
        <View style={[column, { paddingTop: 8 }]}>
          <View accessible accessibilityRole="image" accessibilityLabel={`Step ${step + 1} of ${STEPS.length}`} style={{ flexDirection: "row", justifyContent: "center", gap: 10, paddingVertical: short ? 4 : 12 }}>
            {STEPS.map((s, i) => (
              <View key={s.title} style={{ width: i === step ? 28 : 10, height: 10, borderRadius: 5, borderWidth: 1.5, borderColor: palette.calm, backgroundColor: i <= step ? palette.calm : "transparent" }} />
            ))}
          </View>
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
            <Button kind="quiet" tone="calm" label="Back" disabled={step === 0} onPress={() => go(step - 1)} style={{ flexGrow: 1 }} />
            <Button tone="calm" label={last ? "I’m OK for now" : "Next"} onPress={() => (last ? closeCalm() : go(step + 1))} style={{ flexGrow: 2 }} />
          </View>
        </View>
      )}
    </View>
  );
}

// ---- breathing: in 4, hold 2, out 6 ----------------------------------------------

const PHASES = [
  { word: "Breathe in", seconds: 4, size: 1 },
  { word: "Hold", seconds: 2, size: 1 },
  { word: "Breathe out", seconds: 6, size: 0.55 },
];
const CYCLE = 12;

function phaseAt(second) {
  let t = second % CYCLE;
  for (const p of PHASES) {
    if (t < p.seconds) return { ...p, count: t + 1 };
    t -= p.seconds;
  }
  return { ...PHASES[0], count: 1 };
}

// Starts only when asked. The circle grows and shrinks with the breath; with
// reduced motion the words and the count do it alone.
function Breathing() {
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const [second, setSecond] = useState(null); // null = not started
  const size = useRef(new Animated.Value(0.55)).current;
  const running = second !== null;
  const phase = phaseAt(second ?? 0);
  const still = motionLevel === "Still";

  useEffect(() => {
    if (!running) return undefined;
    const t = setInterval(() => setSecond((s) => s + 1), 1000);
    return () => clearInterval(t);
  }, [running]);

  useEffect(() => {
    if (!running || phase.count !== 1) return;
    announce(phase.word);
    if (!still) Animated.timing(size, { toValue: phase.size, duration: phase.seconds * 1000, easing: Easing.inOut(Easing.ease), useNativeDriver: Platform.OS !== "web" }).start();
  }, [running, phase.word, phase.count, phase.size, phase.seconds, size, still]);

  return (
    <View style={{ marginTop: 20, gap: 16 }}>
      {running ? (
        <View style={{ alignItems: "center", justifyContent: "center", minHeight: 180 }}>
          {still ? null : <Animated.View style={{ position: "absolute", width: 180, height: 180, borderRadius: 90, borderWidth: 2, borderColor: palette.calm, backgroundColor: withAlpha(palette.calm, 0.14), transform: [{ scale: size }] }} />}
          <T as="section">{phase.word}</T>
          <Text style={{ color: palette.calm, fontFamily: palette.fonts.mono, fontSize: 34, lineHeight: 42 }}>{phase.count}</Text>
        </View>
      ) : null}
      <Button
        kind="quiet"
        tone="calm"
        icon={running ? "stop" : "play-arrow"}
        label={running ? "Stop" : "Breathe with me"}
        onPress={() => {
          setSecond(running ? null : 0);
          size.setValue(0.55);
        }}
      />
    </View>
  );
}
