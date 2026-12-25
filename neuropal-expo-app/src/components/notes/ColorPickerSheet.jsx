import { useEffect, useState } from "react";
import { View } from "react-native";
import WheelColorPicker from "react-native-wheel-color-picker";

import { usePalette } from "../../theme/ThemeProvider";
import { Button, Field } from "../primitives";
import { Sheet } from "../Sheet";

// The pen's own colour: a wheel to pull, or its code typed in.

function hexOf(text) {
  const [, short] = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(text.trim()) || [];
  if (!short) return null;
  return `#${(short.length === 3 ? [...short].map((c) => c + c).join("") : short).toLowerCase()}`;
}

export function ColorPickerSheet({ open, color, onPick, onClose }) {
  const palette = usePalette();
  const [text, setText] = useState(color);
  useEffect(() => {
    if (open) setText(color);
  }, [open, color]);
  const hex = hexOf(text);
  return (
    <Sheet
      open={open}
      onClose={onClose}
      title="Your own colour"
      width={420}
      footer={
        <Button
          label="Use this colour"
          disabled={!hex}
          onPress={() => {
            onPick(hex);
            onClose();
          }}
        />
      }
    >
      <View style={{ height: 260 }}>
        <WheelColorPicker color={hex || color} onColorChange={setText} onColorChangeComplete={setText} thumbSize={28} sliderSize={28} gapSize={16} swatches={false} />
      </View>
      <View style={{ flexDirection: "row", alignItems: "flex-end", gap: 12, marginTop: 20 }}>
        <View style={{ width: 52, height: 52, borderRadius: 26, backgroundColor: hex || "transparent", borderWidth: 1.5, borderColor: palette.control }} />
        <Field label="Colour code" value={text} onChangeText={setText} autoCapitalize="none" autoCorrect={false} error={hex ? undefined : "Like #4fc3f7"} style={{ flex: 1 }} />
      </View>
    </Sheet>
  );
}
