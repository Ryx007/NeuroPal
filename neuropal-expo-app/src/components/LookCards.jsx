import { Pressable, View } from "react-native";

import { ThemeOverride, usePalette, useTheme } from "../theme/ThemeProvider";
import { Icon, T, spacePress, withAlpha } from "./primitives";
import { FieldStripView } from "./signal/FieldStrip";

/** Looks side by side, one of them chosen. */
export function Cards({ label, children }) {
  return (
    <View accessibilityRole="radiogroup" aria-label={label} style={{ flexDirection: "row", flexWrap: "wrap", gap: 16 }}>
      {children}
    </View>
  );
}

/** One look to choose: a small live piece of the app in it. */
export function Card({ name, on, appearance, onPress }) {
  const palette = usePalette();
  return (
    <Pressable onPress={onPress} onKeyDown={spacePress(onPress)} accessibilityRole="radio" accessibilityState={{ checked: on }} aria-checked={on} accessibilityLabel={name} style={{ flexGrow: 1, flexBasis: 136, maxWidth: 210 }}>
      <View pointerEvents="none" importantForAccessibility="no-hide-descendants" aria-hidden style={{ padding: 4, borderRadius: 20, borderWidth: 2, borderColor: on ? palette.selectedLine : withAlpha(palette.outline, 0.4) }}>
        <ThemeOverride appearance={appearance}>
          <Sample />
        </ThemeOverride>
      </View>
      <View style={{ flexDirection: "row", alignItems: "center", gap: 6, marginTop: 8, paddingHorizontal: 4 }}>
        {on ? <Icon name="check" size={18} color={palette.selectedLine} /> : null}
        <T as="label" style={{ flex: 1 }}>
          {name}
        </T>
      </View>
    </Pressable>
  );
}

function Sample() {
  const palette = usePalette();
  const { isSignal } = useTheme();
  const { border, shadow } = palette.shape;
  const bar = (width, color) => <View style={{ width, height: 6, borderRadius: 3, backgroundColor: color }} />;
  return (
    <View style={{ height: 104, padding: 10, gap: 8, borderRadius: 14, overflow: "hidden", backgroundColor: palette.surface }}>
      {isSignal && palette.field !== "None" ? <FieldStripView moving={false} height={14} /> : null}
      <View style={{ width: 62, height: 9, borderRadius: isSignal ? 1 : 4, backgroundColor: palette.onSurface }} />
      {bar("80%", palette.onSurfaceVariant)}
      <View style={{ flex: 1, justifyContent: "flex-end" }}>
        <View style={{ width: 66, height: 26 }}>
          {isSignal && shadow ? <View style={{ position: "absolute", left: shadow / 2, top: shadow / 2, width: 66, height: 26, borderRadius: palette.shape.radiusControl / 2, backgroundColor: palette.shadowColor }} /> : null}
          <View style={{ width: 66, height: 26, alignItems: "center", justifyContent: "center", borderRadius: isSignal ? palette.shape.radiusControl / 2 : 13, borderWidth: isSignal ? Math.min(2, border) : 0, borderColor: palette.shadowColor, backgroundColor: palette.accentFill }}>{bar(30, palette.accentInk)}</View>
        </View>
      </View>
    </View>
  );
}
