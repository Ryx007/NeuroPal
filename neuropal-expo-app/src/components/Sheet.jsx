import { useEffect, useRef, useState } from "react";
import { Animated, Easing, Modal, PanResponder, Platform, Pressable, ScrollView, StyleSheet, View } from "react-native";
import { KeyboardAvoidingView } from "react-native-keyboard-controller";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { useLayout } from "../theme/layout";
import { usePalette, useTheme } from "../theme/ThemeProvider";
import { IconButton, Panel, T, Button, withAlpha } from "./primitives";
import { ToastHost } from "./toast";

// A sheet: from below on a phone (a grip, a title, Close), a dialog in the
// middle from 700, or `side` at the right edge. It closes with Close, Android's
// Back, a pull on its top or a tap outside that began outside. With `unsaved`,
// something typed would be lost: every way out asks first. `clear`: the page
// behind stays bright and at least 44 % of it uncovered, for settings that show
// on it at once.
//
//   <Sheet open={open} onClose={…} title="Edit anchor" footer={<Button …/>}>…</Sheet>

const MOVE_MS = 200;
const native = Platform.OS !== "web";

export function Sheet({ open, onClose, title, children, footer, unsaved = false, side = false, clear = false, scroll = true, width = 560 }) {
  // Stays mounted while it slides away.
  const [mounted, setMounted] = useState(open);
  const shown = useRef(new Animated.Value(0)).current;
  const { motionLevel } = useTheme();
  const still = motionLevel === "Still";

  useEffect(() => {
    if (open) setMounted(true);
    if (!open && !mounted) return undefined;
    if (still) {
      shown.setValue(open ? 1 : 0);
      if (!open) setMounted(false);
      return undefined;
    }
    const move = Animated.timing(shown, { toValue: open ? 1 : 0, duration: MOVE_MS, easing: Easing.out(Easing.cubic), useNativeDriver: native });
    move.start(({ finished }) => {
      if (finished && !open) setMounted(false);
    });
    return () => move.stop();
  }, [open, mounted, shown, still]);

  if (!mounted) return null;
  return (
    <SheetWindow shown={shown} onClose={onClose} title={title} footer={footer} unsaved={unsaved} side={side} clear={clear} scroll={scroll} width={width}>
      {children}
    </SheetWindow>
  );
}

function SheetWindow({ shown, onClose, title, children, footer, unsaved, side, clear, scroll, width }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { phone, height, edge } = useLayout();
  const [asking, setAsking] = useState(false);
  const pulled = useRef(new Animated.Value(0)).current;
  const below = phone;
  const atSide = side && !phone;
  const signal = palette.skin === "signal";
  const r = signal ? palette.shape.radius : 28;

  const leave = () => {
    if (unsaved) setAsking(true);
    else onClose();
  };
  const leaveRef = useRef(leave);
  leaveRef.current = leave;

  const pull = useRef(
    PanResponder.create({
      onMoveShouldSetPanResponder: (_, g) => g.dy > 6 && g.dy > Math.abs(g.dx),
      onPanResponderMove: (_, g) => pulled.setValue(Math.max(0, g.dy)),
      onPanResponderRelease: (_, g) => {
        if (g.dy > 90 || g.vy > 1) leaveRef.current();
        Animated.timing(pulled, { toValue: 0, duration: 140, useNativeDriver: false }).start();
      },
      onPanResponderTerminate: () => pulled.setValue(0),
    })
  ).current;

  const move = atSide
    ? { transform: [{ translateX: shown.interpolate({ inputRange: [0, 1], outputRange: [80, 0] }) }], opacity: shown }
    : below
      ? { transform: [{ translateY: shown.interpolate({ inputRange: [0, 1], outputRange: [height * 0.4, 0] }) }] }
      : { transform: [{ translateY: shown.interpolate({ inputRange: [0, 1], outputRange: [16, 0] }) }], opacity: shown };
  const Body = scroll ? ScrollView : View;

  return (
    <Modal transparent visible animationType="none" statusBarTranslucent navigationBarTranslucent onRequestClose={leave} aria-label={title}>
      <KeyboardAvoidingView behavior="padding" style={{ flex: 1 }}>
        <View
          style={{
            flex: 1,
            paddingTop: below ? insets.top + 24 : atSide ? 0 : insets.top + 24,
            paddingBottom: below || atSide ? 0 : insets.bottom + 24,
            paddingHorizontal: below || atSide ? 0 : edge,
            justifyContent: below ? "flex-end" : atSide ? "flex-start" : "center",
            alignItems: atSide ? "flex-end" : "center",
          }}
        >
          {clear ? null : <Animated.View style={[StyleSheet.absoluteFill, { backgroundColor: "#000000", opacity: shown.interpolate({ inputRange: [0, 1], outputRange: [0, 0.55] }) }]} />}
          {/* Screen readers have Close; this is for fingers and mice. */}
          <Pressable onPress={leave} accessible={false} tabIndex={-1} importantForAccessibility="no" style={StyleSheet.absoluteFill} />
          {/* Two views: the opening runs natively, the pull follows the finger. */}
          <Animated.View style={{ flexShrink: 1, width: "100%", maxWidth: atSide ? 400 : width, height: atSide ? "100%" : undefined, maxHeight: clear && !atSide ? height * 0.56 : undefined, transform: [{ translateY: pulled }] }}>
          <Animated.View
            accessibilityViewIsModal
            style={[
              {
                flexShrink: 1,
                ...(clear ? { elevation: 12, shadowColor: "#000000", shadowOpacity: 0.35, shadowRadius: 20, shadowOffset: { width: 0, height: -2 } } : null),
                height: atSide ? "100%" : undefined,
                borderTopLeftRadius: atSide ? 0 : r,
                borderTopRightRadius: atSide ? 0 : r,
                borderBottomLeftRadius: below || atSide ? 0 : r,
                borderBottomRightRadius: below || atSide ? 0 : r,
                borderWidth: signal ? Math.max(1, palette.shape.border) : 1,
                borderBottomWidth: below ? 0 : signal ? Math.max(1, palette.shape.border) : 1,
                borderColor: signal ? palette.line : withAlpha(palette.outline, 0.35),
                backgroundColor: palette.surfaceContainer,
                paddingTop: atSide ? insets.top : 0,
              },
              move,
            ]}
          >
            <View {...(below ? pull.panHandlers : null)} style={{ paddingLeft: 20, paddingRight: 8, paddingTop: below ? 8 : 12 }}>
              {below ? <View style={{ alignSelf: "center", width: 40, height: 4, borderRadius: 2, marginRight: 12, backgroundColor: withAlpha(palette.outline, 0.7) }} /> : null}
              <View style={{ flexDirection: "row", alignItems: "center", minHeight: 56 }}>
                <T as="section" style={{ flex: 1 }}>
                  {title}
                </T>
                <IconButton icon="close" label="Close" onPress={leave} />
              </View>
            </View>
            <Body
              {...(scroll
                ? { style: { flexShrink: 1 }, contentContainerStyle: { paddingHorizontal: 20, paddingTop: 4, paddingBottom: footer ? 16 : insets.bottom + 24 }, keyboardShouldPersistTaps: "handled" }
                : { style: { flexShrink: 1, paddingBottom: footer ? 0 : insets.bottom } })}
            >
              {children}
            </Body>
            {footer ? (
              <View
                style={{
                  flexDirection: "row",
                  flexWrap: "wrap",
                  alignItems: "center",
                  gap: 12,
                  paddingHorizontal: 20,
                  paddingTop: 12,
                  paddingBottom: (below || atSide ? insets.bottom : 0) + 16,
                  borderTopWidth: StyleSheet.hairlineWidth,
                  borderTopColor: withAlpha(palette.outline, 0.5),
                }}
              >
                {footer}
              </View>
            ) : null}
          </Animated.View>
          </Animated.View>
          {asking ? <AskToLeave onStay={() => setAsking(false)} onLeave={onClose} /> : null}
          <ToastHost />
        </View>
      </KeyboardAvoidingView>
    </Modal>
  );
}

function AskToLeave({ onStay, onLeave }) {
  return (
    <View accessibilityViewIsModal style={[StyleSheet.absoluteFill, { alignItems: "center", justifyContent: "center", padding: 20, backgroundColor: "rgba(0,0,0,0.6)" }]}>
      <Panel style={{ width: "100%", maxWidth: 400 }}>
        <T as="section">Leave without saving?</T>
        <T as="body" tone="dim" style={{ marginTop: 8 }}>
          What you typed here will be gone.
        </T>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 20 }}>
          <Button label="Keep editing" onPress={onStay} />
          <Button kind="quiet" label="Leave" onPress={onLeave} />
        </View>
      </Panel>
    </View>
  );
}
