import { useEffect, useRef, useState } from "react";
import { AccessibilityInfo, Animated, PanResponder, Platform, Pressable, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { announce } from "../services/announce";
import { useLayout } from "../theme/layout";
import { usePalette, useTheme } from "../theme/ThemeProvider";
import { Icon, IconButton, withAlpha } from "./primitives";

// Short messages at the bottom, over everything:
//
//   Toast.show({ type, text1, text2?, action?: { label, onPress }, visibilityTime? })
//   undoToast("Task deleted", () => dispatch(restore…))      6 seconds to take it back
//
// Each one is read out too. The card owns its timer, its close button and its
// swipe; Android's "time to take action" setting makes it stay longer.

const STAY_MS = 5000;
export const UNDO_MS = 6000;

let count = 0;
let waiting = null; // shown before any host was there (the start of the app)
const hosts = []; // the newest is on top: a sheet has its own, over the app's

function say({ text1, text2, action }) {
  return [text1, text2, action ? `${action.label} is available.` : ""]
    .filter(Boolean)
    .map((s) => (/[.!?…]$/.test(s) ? s : `${s}.`))
    .join(" ");
}

const Toast = {
  show(options) {
    announce(say(options), { assertive: options.type === "error" });
    const toast = { ...options, key: (count += 1) };
    if (hosts.length) hosts.at(-1)(toast);
    else waiting = toast;
  },
  hide() {
    hosts.at(-1)?.(null);
  },
};
export default Toast;

export function undoToast(text, onUndo) {
  Toast.show({ text1: text, action: { label: "Undo", onPress: onUndo }, visibilityTime: UNDO_MS });
}

/** `above`: what is at the bottom already (the bar). */
export function ToastHost({ above = 0 }) {
  const insets = useSafeAreaInsets();
  const { side } = useLayout();
  const [toast, setToast] = useState(null);

  useEffect(() => {
    hosts.push(setToast);
    if (waiting) {
      setToast(waiting);
      waiting = null;
    }
    return () => {
      hosts.splice(hosts.indexOf(setToast), 1);
    };
  }, []);

  if (!toast) return null;
  return (
    <View pointerEvents="box-none" style={{ position: "absolute", left: above ? 0 : side, right: 0, bottom: insets.bottom + above + 12, alignItems: "center", paddingHorizontal: 12, zIndex: 90, elevation: 90 }}>
      <Card key={toast.key} toast={toast} onDone={() => setToast((now) => (now?.key === toast.key ? null : now))} />
    </View>
  );
}

function Card({ toast, onDone }) {
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const { type, text1, text2, action, visibilityTime = STAY_MS } = toast;
  const still = motionLevel === "Still";
  const shown = useRef(new Animated.Value(still ? 1 : 0)).current;
  const slide = useRef(new Animated.Value(0)).current;
  const done = useRef(onDone);
  done.current = onDone;

  useEffect(() => {
    if (!still) Animated.timing(shown, { toValue: 1, duration: 160, useNativeDriver: Platform.OS !== "web" }).start();
    let timer = null;
    let gone = false;
    const wait = (ms) => {
      if (!gone) timer = setTimeout(() => done.current(), ms);
    };
    const asked = AccessibilityInfo.getRecommendedTimeoutMillis?.(visibilityTime);
    if (asked?.then) asked.then((ms) => wait(Math.max(visibilityTime, ms || 0))).catch(() => wait(visibilityTime));
    else wait(visibilityTime);
    return () => {
      gone = true;
      clearTimeout(timer);
    };
  }, [shown, still, visibilityTime]);

  const pan = useRef(
    PanResponder.create({
      onMoveShouldSetPanResponder: (_, g) => Math.abs(g.dx) > 12 && Math.abs(g.dx) > Math.abs(g.dy),
      onPanResponderMove: (_, g) => slide.setValue(g.dx),
      onPanResponderRelease: (_, g) => {
        if (Math.abs(g.dx) > 70) done.current();
        else Animated.spring(slide, { toValue: 0, useNativeDriver: false }).start();
      },
      onPanResponderTerminate: () => slide.setValue(0),
    })
  ).current;

  const signal = palette.skin === "signal";
  return (
    <Animated.View
      {...pan.panHandlers}
      style={{
        width: "100%",
        maxWidth: 520,
        flexDirection: "row",
        alignItems: "center",
        paddingLeft: 16,
        paddingRight: 4,
        paddingVertical: 4,
        gap: 10,
        borderRadius: signal ? palette.shape.radiusMedium : 18,
        borderWidth: signal ? 1.5 : 1,
        borderColor: signal ? palette.control : withAlpha(palette.outline, 0.6),
        backgroundColor: palette.surfaceContainer,
        opacity: shown,
        transform: [{ translateX: slide }],
      }}
    >
      {type === "error" ? <Icon name="error-outline" size={22} color={palette.error} /> : type === "success" ? <Icon name="check" size={22} color={palette.calm} /> : null}
      <View style={{ flex: 1, paddingVertical: 8 }}>
        {text1 ? <Text style={{ color: palette.onSurface, fontFamily: palette.fonts.bodySemi, fontSize: 15, lineHeight: 21 }}>{text1}</Text> : null}
        {text2 ? <Text style={{ color: palette.onSurface, fontFamily: palette.fonts.body, fontSize: 14, lineHeight: 20 }}>{text2}</Text> : null}
      </View>
      {action ? (
        <Pressable
          onPress={() => {
            done.current();
            action.onPress();
          }}
          accessibilityRole="button"
          accessibilityLabel={action.label}
          style={{ minHeight: 48, justifyContent: "center", paddingHorizontal: 12 }}
        >
          <Text style={{ color: palette.accentText, fontFamily: palette.fonts.bodyBold, fontSize: 16, lineHeight: 22 }}>{action.label}</Text>
        </Pressable>
      ) : null}
      <IconButton icon="close" size={20} label="Close this message" color={palette.onSurfaceVariant} onPress={() => done.current()} />
    </Animated.View>
  );
}
