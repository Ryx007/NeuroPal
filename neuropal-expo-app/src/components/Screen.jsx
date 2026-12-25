import { useNavigation, useScrollToTop } from "@react-navigation/native";
import { useRef } from "react";
import { View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";
import { KeyboardSafeScrollView } from "./KeyboardSafeScrollView";
import { IconButton, T } from "./primitives";

// A page: the title in large words, then its sections, scrolling together.
// `back` puts a way back beside the title (a page inside another one); `width`
// is how wide the content may get. `scroll={false}` for a page that scrolls
// something of its own; with `bleed` that reaches the edges.
export function Screen({ title, back = false, actions, children, width = 720, scroll = true, bleed = false, header = null, onBack }) {
  const navigation = useNavigation();
  const insets = useSafeAreaInsets();
  const palette = usePalette();
  const { edge, short, phone } = useLayout();
  const list = useRef(null);
  useScrollToTop(list); // a tap on the place you are in
  const sides = {
    paddingLeft: Math.max(edge, phone ? insets.left : 0),
    paddingRight: Math.max(edge, insets.right),
  };

  const top = (
    <>
      {header}
      {title || back || actions ? (
        <View style={{ flexDirection: "row", alignItems: "center", gap: 4, minHeight: 48, marginLeft: back ? -12 : 0 }}>
          {back ? <IconButton icon="arrow-back" label="Back" onPress={onBack || (() => (navigation.canGoBack() ? navigation.goBack() : navigation.navigate("Home")))} /> : null}
          <T as={short ? "section" : "page"} style={{ flex: 1 }}>
            {title}
          </T>
          {actions}
        </View>
      ) : null}
    </>
  );
  const column = { width: "100%", maxWidth: width, alignSelf: "center" };

  return (
    <View style={{ flex: 1, backgroundColor: palette.surface }}>
      {scroll ? (
        <KeyboardSafeScrollView
          ref={list}
          style={{ flex: 1 }}
          contentContainerStyle={{ ...sides, paddingTop: insets.top + (short ? 4 : 16), paddingBottom: 40 }}
        >
          <View style={column}>
            {top}
            {children}
          </View>
        </KeyboardSafeScrollView>
      ) : (
        <View style={{ flex: 1, ...(bleed ? null : sides), paddingTop: insets.top + (short ? 4 : 16) }}>
          {bleed ? <View style={sides}>{top}</View> : null}
          <View style={bleed ? { flex: 1 } : [column, { flex: 1 }]}>
            {bleed ? null : top}
            {children}
          </View>
        </View>
      )}
      {/* What scrolls never runs under the phone's clock. */}
      {insets.top ? <View pointerEvents="none" style={{ position: "absolute", top: 0, left: 0, right: 0, height: insets.top, backgroundColor: palette.surface }} /> : null}
    </View>
  );
}
