import { useMemo, useRef } from "react";
import { Platform, Pressable, TextInput, View } from "react-native";
import { Gesture, GestureDetector } from "react-native-gesture-handler";

import { usePalette } from "../../theme/ThemeProvider";
import { Icon, T, withAlpha } from "../primitives";
import { MarkdownBlocks } from "./markdownPreview";

const LONGEST = 20000; // what the server takes for one box

/** Typed text on the page: rendered, or its plain source while you write. */
export function TextBox({ block, scale, style, inert, held, writing, onTake, onWrite, onHeight }) {
  const palette = usePalette();
  const size = 15 * scale;
  return (
    <View
      pointerEvents={inert ? "none" : "auto"}
      onLayout={(e) => onHeight(e.nativeEvent.layout.height)}
      style={[{ position: "absolute", borderWidth: 1.5, borderRadius: palette.skin === "signal" ? 0 : 10, borderColor: held ? palette.selectedLine : "transparent", backgroundColor: held ? withAlpha(palette.surface, 0.6) : "transparent" }, style]}
    >
      {writing ? (
        <TextInput
          value={block.content}
          onChangeText={onWrite}
          multiline
          autoFocus
          scrollEnabled={false}
          maxLength={LONGEST}
          textAlignVertical="top"
          placeholder={"Write. **bold**, - list, $x^2$ for maths"}
          placeholderTextColor={palette.onSurfaceVariant}
          accessibilityLabel="Text"
          style={[{ minHeight: 48, padding: 8, color: palette.onSurface, fontFamily: palette.fonts.body, fontSize: size, lineHeight: Math.round(size * 1.5) }, Platform.OS === "web" ? { outlineStyle: "none", fieldSizing: "content" } : null]}
        />
      ) : (
        <Pressable onPress={onTake} accessibilityRole="button" accessibilityHint="Opens it for writing" style={{ minHeight: 48, padding: 8 }}>
          {block.content.trim() ? <MarkdownBlocks markdown={block.content} palette={palette} fontSize={size} /> : <T tone="dim">Empty text</T>}
        </Pressable>
      )}
    </View>
  );
}

/** Moves the box in hand: a finger, the pen or the mouse pulls it. The arrows in
 * the tools do the same, so screen readers skip it. */
export function Grip({ draw, left, top, below, onMove, onDone }) {
  const palette = usePalette();
  const calls = useRef({});
  calls.current = { onMove, onDone };
  const pull = useMemo(
    () =>
      Gesture.Pan()
        .runOnJS(true)
        .minDistance(2)
        .blocksExternalGesture(draw)
        .onUpdate((e) => calls.current.onMove(e.translationX, e.translationY))
        .onFinalize((e, ended) => calls.current.onDone(ended ? e.translationX : 0, ended ? e.translationY : 0)),
    [draw]
  );
  return (
    <GestureDetector gesture={pull} touchAction="none">
      <View
        collapsable={false}
        importantForAccessibility="no-hide-descendants"
        aria-hidden
        style={{ position: "absolute", left, top: top >= 52 ? top - 52 : below + 4, width: 48, height: 48, alignItems: "center", justifyContent: "center", borderRadius: palette.skin === "signal" ? 0 : 14, backgroundColor: palette.selected, borderWidth: 1.5, borderColor: palette.selectedLine }}
      >
        <Icon name="open-with" size={22} color={palette.selectedInk} />
      </View>
    </GestureDetector>
  );
}
