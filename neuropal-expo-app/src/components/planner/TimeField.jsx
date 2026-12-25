import { useState } from "react";
import { TextInput, View } from "react-native";

import { usePalette } from "../../theme/ThemeProvider";
import { IconButton, T } from "../primitives";

// A time of day: type it, or step it (an hour, five minutes). 24 hours, so there
// is nothing to mix up between morning and evening.

const two = (n) => String(n).padStart(2, "0");

export function TimeField({ label, value, onChange }) {
  const step = (hours, minutes) => {
    const total = (value.hour * 60 + value.minute + hours * 60 + minutes + 1440) % 1440;
    onChange({ hour: Math.floor(total / 60), minute: total % 60 });
  };
  return (
    <View>
      <T as="label" style={{ marginBottom: 6 }}>
        {label}
      </T>
      <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 8 }}>
        <Part label="Hour" value={value.hour} max={23} onChange={(hour) => onChange({ ...value, hour })} onStep={(d) => step(d, 0)} />
        <T as="page">:</T>
        <Part label="Minute" value={value.minute} max={59} onChange={(minute) => onChange({ ...value, minute })} onStep={(d) => step(0, d * 5)} />
      </View>
    </View>
  );
}

function Part({ label, value, max, onChange, onStep }) {
  const palette = usePalette();
  const [draft, setDraft] = useState(null); // while typing
  // Counts as it is typed, so Save never misses it.
  const type = (text) => {
    const digits = text.replace(/\D/g, "").slice(0, 2);
    setDraft(digits);
    if (digits) onChange(Math.min(max, parseInt(digits, 10)));
  };
  return (
    <View style={{ flexDirection: "row", alignItems: "center" }}>
      <IconButton
        icon="remove"
        label={`${label} earlier`}
        onPress={() => {
          setDraft(null);
          onStep(-1);
        }}
      />
      <TextInput
        value={draft ?? two(value)}
        onFocus={() => setDraft(two(value))}
        onChangeText={type}
        onBlur={() => setDraft(null)}
        keyboardType="number-pad"
        selectTextOnFocus
        accessibilityLabel={label}
        style={{
          minWidth: 68,
          minHeight: 56,
          textAlign: "center",
          borderWidth: 1.5,
          borderColor: palette.control,
          borderRadius: palette.skin === "signal" ? palette.shape.radiusControl : 16,
          backgroundColor: palette.surfaceLowest,
          color: palette.onSurface,
          fontFamily: palette.fonts.mono,
          fontSize: 26,
        }}
      />
      <IconButton
        icon="add"
        label={`${label} later`}
        onPress={() => {
          setDraft(null);
          onStep(1);
        }}
      />
    </View>
  );
}
