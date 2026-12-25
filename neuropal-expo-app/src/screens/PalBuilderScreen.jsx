import { useIsFocused } from "@react-navigation/native";
import * as Speech from "expo-speech";
import { useEffect, useRef, useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { Pal } from "../components/pal/Pal";
import { Button, Choices, Field, T, Toggle } from "../components/primitives";
import { Screen } from "../components/Screen";
import { undoToast } from "../components/toast";
import { patchPal } from "../store/slices/lookSlice";
import { useLayout } from "../theme/layout";
import { PAL_OPTIONS, normalizePal, palLine } from "../theme/tokens";

// Your Pal: every pick applies at once and shows on his face.

const same = (list) => list.map((v) => ({ value: v, label: v }));
const LOOK = [
  ["shape", "Shape", same(Object.keys(PAL_OPTIONS.shape))],
  ["colour", "Colour", same(Object.keys(PAL_OPTIONS.colour))],
  ["eyes", "Eyes", same(PAL_OPTIONS.eyes)],
  ["mouth", "Mouth", same(PAL_OPTIONS.mouth)],
  ["extra", "Extra", same(PAL_OPTIONS.extra)],
];
const other = (list, now) => {
  const rest = list.filter((x) => x !== now);
  return rest[Math.floor(Math.random() * rest.length)];
};

export function PalBuilderScreen() {
  const dispatch = useDispatch();
  const focused = useIsFocused();
  const { phone } = useLayout();
  const pal = normalizePal(useSelector((s) => s.look.pal));
  const reading = useSelector((s) => s.reader.playing);
  const [name, setName] = useState(pal.name);
  const [speaking, setSpeaking] = useState(false);
  const set = (patch) => dispatch(patchPal(patch));

  useEffect(() => setName(pal.name), [pal.name]);
  // The name counts however the page is left.
  const draft = useRef(name);
  draft.current = name;
  const saveName = () => set({ name: draft.current.trim().slice(0, 14) || "Pal" });
  const saveRef = useRef(saveName);
  saveRef.current = saveName;
  useEffect(() => {
    if (focused) return undefined;
    if (draft.current.trim() !== pal.name) saveRef.current();
    Speech.stop();
    setSpeaking(false);
    return undefined;
  }, [focused]); // eslint-disable-line react-hooks/exhaustive-deps

  const surprise = () => {
    const before = pal;
    set({
      shape: other(Object.keys(PAL_OPTIONS.shape), pal.shape),
      colour: other(Object.keys(PAL_OPTIONS.colour), pal.colour),
      eyes: other(PAL_OPTIONS.eyes, pal.eyes),
      mouth: other(PAL_OPTIONS.mouth.filter((m) => m !== "None"), pal.mouth),
      extra: other(PAL_OPTIONS.extra, pal.extra),
    });
    undoToast("A new face", () => set(before));
  };
  const hear = () => {
    const [rate, pitch] = PAL_OPTIONS.voice[pal.voice];
    const end = () => setSpeaking(false);
    setSpeaking(true);
    Speech.speak(palLine(pal, "your notes"), { rate, pitch, language: "en", onDone: end, onStopped: end, onError: end });
  };

  const face = (
    <View style={{ alignItems: "center", gap: 12, paddingVertical: 8 }}>
      <Pal pal={pal} size={phone ? 168 : 240} speaking={speaking} />
      <T as="body" tone="dim" style={{ textAlign: "center" }}>
        {palLine(pal, "your notes")}
      </T>
      <Button kind="quiet" icon="casino" label="Surprise me" onPress={surprise} style={{ alignSelf: "center" }} />
    </View>
  );
  const choices = (
    <View style={{ gap: 24 }}>
      <Field label="Name" value={name} onChangeText={setName} onBlur={saveName} onSubmitEditing={saveName} maxLength={14} returnKeyType="done" />
      {LOOK.map(([key, label, options]) => (
        <Choices key={key} label={label} value={pal[key]} options={options.map((o) => ({ ...o, accessibilityLabel: `${label}: ${o.label}` }))} onChange={(v) => set({ [key]: v })} />
      ))}
      <Choices label="How he talks" value={pal.talk} options={same(Object.keys(PAL_OPTIONS.talk))} onChange={(talk) => set({ talk })} />
      <View style={{ gap: 8 }}>
        <Choices label="Voice" value={pal.voice} options={same(Object.keys(PAL_OPTIONS.voice))} onChange={(voice) => set({ voice })} />
        <Button kind="plain" icon="volume-up" label={reading ? "Pause the reader to hear it" : "Hear it"} disabled={reading || speaking} onPress={hear} />
      </View>
      <Toggle title="May suggest talking to people" note="When a day is hard, he can bring up someone you trust." value={pal.people} onChange={(people) => set({ people })} />
    </View>
  );

  return (
    <Screen title="Your Pal" back width={960}>
      {phone ? (
        <>
          {face}
          {choices}
        </>
      ) : (
        <View style={{ flexDirection: "row", gap: 48 }}>
          <View style={{ flex: 2 }}>{face}</View>
          <View style={{ flex: 3 }}>{choices}</View>
        </View>
      )}
    </Screen>
  );
}
