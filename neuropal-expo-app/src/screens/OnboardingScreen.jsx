import { useEffect, useRef, useState } from "react";
import { AccessibilityInfo, Platform, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { Front } from "../components/Front";
import { Card, Cards } from "../components/LookCards";
import { AnchorEditor } from "../components/planner/AnchorEditor";
import { Button, Choices, IconButton, Row, Rows, Section, T, Toggle } from "../components/primitives";
import { undoToast } from "../components/toast";
import { changeSettings, readerSettings } from "../reader/settings";
import { askForAlarms } from "../services/alarms";
import { applyAppearance, selectAppearance } from "../store/appearance";
import { removeAnchor, restoreDayItem } from "../store/slices/homeSlice";
import { completeOnboarding } from "../store/slices/onboardingSlice";
import { setReduceMotion } from "../store/slices/uiSlice";
import { SIGNAL_PRESETS, matchPreset } from "../theme/tokens";
import { clock } from "../utils/time";

// The first two minutes: how it looks, and what happens every day. Both apply at
// once, both can be skipped, and both have their page later.

const LOOKS = [
  { name: "Signal, dark", skin: "signal", signal: SIGNAL_PRESETS.Signal },
  { name: "Signal, light", skin: "signal", signal: SIGNAL_PRESETS.Concrete },
  { name: "Signal, quiet", skin: "signal", signal: SIGNAL_PRESETS["Night lab"] },
  { name: "Classic, dark", skin: "classic", theme: "dark" },
  { name: "Classic, light", skin: "classic", theme: "light" },
  { name: "High contrast", skin: "classic", theme: "contrast" },
];
const LETTERS = [
  { value: "skin", label: "Plain" },
  { value: "atkinson", label: "Easy to tell apart" },
  { value: "dyslexic", label: "For dyslexia" },
];

export function OnboardingScreen() {
  const dispatch = useDispatch();
  const [step, setStep] = useState(0);
  const done = () => dispatch(completeOnboarding());
  const Step = [LookStep, DayStep][step];
  return (
    <Front
      key={step}
      width={640}
      footer={
        step === 0 ? (
          <>
            <Button label="Next" onPress={() => setStep(1)} />
            <Button kind="plain" label="Skip" accessibilityLabel="Skip the first steps" onPress={done} />
          </>
        ) : (
          <>
            <Button
              label="Start"
              onPress={async () => {
                await askForAlarms();
                done();
              }}
            />
            <Button kind="plain" label="Back" onPress={() => setStep(0)} />
          </>
        )
      }
    >
      <Step />
    </Front>
  );
}

// A new step starts at its title, for screen readers too.
function Title({ step, children }) {
  const ref = useRef(null);
  useEffect(() => {
    if (step === 1 || !ref.current) return;
    if (Platform.OS === "web") ref.current.focus();
    else AccessibilityInfo.sendAccessibilityEvent(ref.current, "focus");
  }, [step]);
  return (
    <View style={{ marginBottom: 20 }}>
      <T as="note">{`${step} of 2`}</T>
      <T ref={ref} as="page" tabIndex={-1}>
        {children}
      </T>
    </View>
  );
}

function LookStep() {
  const dispatch = useDispatch();
  const current = useSelector(selectAppearance);
  const reduceMotion = useSelector((s) => s.ui.reduceMotion);
  const letters = useSelector((s) => readerSettings(s).font);
  const isOn = (l) => l.skin === current.skin && (l.signal ? SIGNAL_PRESETS[matchPreset(current.signal)] === l.signal : current.classic.theme === l.theme);
  return (
    <>
      <Title step={1}>How should it look?</Title>
      <Cards label="Look">
        {LOOKS.map((l) => {
          const next = { ...current, skin: l.skin, ...(l.signal ? { signal: { ...l.signal } } : { classic: { ...current.classic, theme: l.theme } }) };
          return <Card key={l.name} name={l.name} on={isOn(l)} appearance={next} onPress={() => dispatch(applyAppearance(next))} />;
        })}
      </Cards>
      <Section>
        <Toggle title="Less motion" note="Nothing slides, breathes or drifts." value={reduceMotion} onChange={(v) => dispatch(setReduceMotion(v))} />
        <Choices label="Letters in your documents" value={letters} options={LETTERS} onChange={(font) => changeSettings({ font })} style={{ marginTop: 16 }} />
      </Section>
    </>
  );
}

function DayStep() {
  const dispatch = useDispatch();
  const anchors = useSelector((s) => s.home.anchors);
  const [editing, setEditing] = useState(null); // null | "new" | an anchor
  return (
    <>
      <Title step={2}>What happens every day?</Title>
      <T as="body" style={{ marginBottom: 12 }}>
        These are examples. NeuroPal rings at their times: change them, or take away what isn’t you.
      </T>
      <Rows>
        {anchors.map((a) => (
          <Row
            key={a.id}
            title={a.title}
            note={clock(a.time)}
            onPress={() => setEditing(a)}
            accessibilityHint="Change it"
            right={
              <IconButton
                icon="close"
                size={22}
                label={`Take away ${a.title}`}
                onPress={() => {
                  dispatch(removeAnchor(a.id));
                  undoToast(`“${a.title}” taken away`, () => dispatch(restoreDayItem({ section: "anchors", item: a })));
                }}
              />
            }
          />
        ))}
      </Rows>
      <Button kind="plain" icon="add" label="Add another" onPress={() => setEditing("new")} />
      <AnchorEditor open={Boolean(editing)} anchor={editing === "new" ? null : editing} onClose={() => setEditing(null)} />
    </>
  );
}
