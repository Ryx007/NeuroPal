import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { setSpeakEquations, setVoice, setWpm } from "../../store/slices/uiSlice";
import { Choices, IconButton, T } from "../primitives";
import { VoicePicker } from "../VoicePicker";

const TONES = [
  { value: "soft", label: "Higher" },
  { value: "natural", label: "As it is" },
  { value: "deep", label: "Deeper" },
];
const EQUATIONS = [
  { value: "off", label: "Skip them" },
  { value: "placeholder", label: "Say “equation”" },
  { value: "aloud", label: "Read them" },
];

export function ReadingTopic() {
  const dispatch = useDispatch();
  const { wpm, voice, speakEquations } = useSelector((s) => s.ui);
  return (
    <View style={{ gap: 28 }}>
      <View>
        <T as="label">Speed</T>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 8, marginLeft: -12 }}>
          <IconButton icon="remove" label="Slower" disabled={wpm <= 80} onPress={() => dispatch(setWpm(Math.max(80, wpm - 10)))} />
          <T as="strong" accessibilityLiveRegion="polite" style={{ minWidth: 168, textAlign: "center" }}>{`${wpm} words a minute`}</T>
          <IconButton icon="add" label="Faster" disabled={wpm >= 600} onPress={() => dispatch(setWpm(Math.min(600, wpm + 10)))} />
        </View>
      </View>
      <Choices label="Pitch" value={voice} options={TONES} onChange={(v) => dispatch(setVoice(v))} />
      <Choices label="Equations" value={speakEquations} options={EQUATIONS} onChange={(v) => dispatch(setSpeakEquations(v))} />
      <VoicePicker />
    </View>
  );
}
