import { View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";
import { openCalm } from "./calm/calm";
import { KeyboardSafeScrollView } from "./KeyboardSafeScrollView";
import { Button } from "./primitives";

/** A page before the app itself (sign-in, the first steps): one column, and Calm
 * at its foot, which needs neither an account nor a connection. */
export function Front({ children, footer, width = 400 }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { edge, short, big } = useLayout();
  const sides = { paddingLeft: Math.max(edge, insets.left), paddingRight: Math.max(edge, insets.right) };
  const column = { width: "100%", maxWidth: width, alignSelf: "center" };
  return (
    <View style={{ flex: 1, backgroundColor: palette.surface, paddingTop: insets.top }}>
      <KeyboardSafeScrollView style={{ flex: 1 }} contentContainerStyle={{ flexGrow: 1, ...sides, paddingTop: short || big ? 16 : 40, paddingBottom: 24 }}>
        <View style={[column, { flexGrow: 1 }]}>{children}</View>
      </KeyboardSafeScrollView>
      <View style={{ ...sides, paddingTop: 8, paddingBottom: insets.bottom + (short ? 4 : 12) }}>
        <View style={[column, { flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 12 }]}>
          {footer}
          <Button kind="plain" tone="calm" icon="spa" label="Calm" accessibilityLabel="Calm: open the calming steps" onPress={() => openCalm()} style={{ marginLeft: "auto" }} />
        </View>
      </View>
    </View>
  );
}
