import { useMemo, useRef, useState } from "react";
import { PanResponder, Platform, Pressable, StyleSheet, Text, View } from "react-native";

import { usePalette } from "../../theme/ThemeProvider";
import { IconButton, spacePress, T, withAlpha } from "../primitives";

// The few controls only the reader has.

const web = Platform.OS === "web";
const KNOB = 22;

/**
 * A slider. `onSlide(v)` while the finger moves, `onDone(v)` when it lets go;
 * a screen reader and the keys move it by `step(value, by)` and are done at once.
 * `mark`: a second place on it. `bubble(v)`: what stands above the knob meanwhile.
 */
export function Slider({ value, min = 0, max, step, onSlide, onDone, label, valueText, mark = null, bubble = null, style }) {
  const palette = usePalette();
  const [width, setWidth] = useState(0);
  const [held, setHeld] = useState(null);
  const now = useRef({});
  now.current = { value, min, max, width, onSlide, onDone };

  const pan = useMemo(() => {
    let start = 0;
    const at = (x) => {
      const { min: a, max: b, width: w } = now.current;
      return a + (b - a) * Math.min(1, Math.max(0, (x - KNOB / 2) / Math.max(1, w - KNOB)));
    };
    const move = (x) => {
      const v = at(x);
      setHeld(v);
      now.current.onSlide?.(v);
      return v;
    };
    return PanResponder.create({
      onStartShouldSetPanResponder: () => true,
      onMoveShouldSetPanResponder: (_, g) => Math.abs(g.dx) > Math.abs(g.dy),
      onPanResponderTerminationRequest: () => false,
      onPanResponderGrant: (e) => move((start = e.nativeEvent.locationX)),
      onPanResponderMove: (_, g) => move(start + g.dx),
      onPanResponderRelease: (_, g) => {
        const v = move(start + g.dx);
        setHeld(null);
        now.current.onDone(v);
      },
      onPanResponderTerminate: () => setHeld(null),
    });
  }, []);

  const by = (n) => onDone(Math.min(max, Math.max(min, step(value, n))));
  const keys = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 10, PageDown: -10 };
  const share = (v) => (max > min ? Math.min(1, Math.max(0, (v - min) / (max - min))) : 0);
  const x = (v) => KNOB / 2 + share(v) * Math.max(0, width - KNOB);
  const shown = held ?? value;
  const said = held !== null && bubble ? bubble(held).join(", ") : valueText;

  return (
    <View
      {...pan.panHandlers}
      onLayout={(e) => setWidth(e.nativeEvent.layout.width)}
      accessible
      accessibilityRole="adjustable"
      accessibilityLabel={label}
      accessibilityValue={{ text: said }}
      accessibilityActions={[{ name: "increment" }, { name: "decrement" }]}
      onAccessibilityAction={(e) => by(e.nativeEvent.actionName === "increment" ? 1 : -1)}
      {...(web
        ? {
            tabIndex: 0,
            "aria-valuemin": Math.round(min),
            "aria-valuemax": Math.round(max),
            "aria-valuenow": Math.round(shown),
            "aria-valuetext": said,
            onKeyDown: (e) => {
              if (!keys[e.key]) return;
              e.preventDefault();
              e.stopPropagation();
              by(keys[e.key]);
            },
          }
        : null)}
      style={[{ height: 48, justifyContent: "center" }, web ? { cursor: "pointer", touchAction: "none", userSelect: "none" } : null, style]}
    >
      <View pointerEvents="none" style={{ height: 4, borderRadius: 2, marginHorizontal: KNOB / 2, backgroundColor: withAlpha(palette.outline, 0.6) }}>
        <View style={{ width: `${share(shown) * 100}%`, height: 4, borderRadius: 2, backgroundColor: palette.selectedLine }} />
      </View>
      {mark !== null && width ? <View pointerEvents="none" style={{ position: "absolute", left: x(mark) - 1.5, width: 3, height: 18, borderRadius: 1.5, backgroundColor: palette.onSurface }} /> : null}
      {width ? (
        <View
          pointerEvents="none"
          style={{ position: "absolute", left: x(shown) - KNOB / 2, width: KNOB, height: KNOB, borderRadius: KNOB / 2, backgroundColor: palette.selectedLine, borderWidth: 3, borderColor: palette.surfaceContainer, transform: [{ scale: held === null ? 1 : 1.25 }] }}
        />
      ) : null}
      {held !== null && bubble ? <Bubble at={x(held)} width={width} lines={bubble(held)} /> : null}
    </View>
  );
}

function Bubble({ at, width, lines }) {
  const palette = usePalette();
  const [w, setW] = useState(0);
  return (
    <View
      pointerEvents="none"
      onLayout={(e) => setW(e.nativeEvent.layout.width)}
      style={{
        position: "absolute",
        bottom: 46,
        left: Math.max(0, Math.min(width - w, at - w / 2)),
        maxWidth: Math.min(280, width),
        opacity: w ? 1 : 0,
        paddingHorizontal: 14,
        paddingVertical: 8,
        borderRadius: 12,
        borderWidth: 1,
        borderColor: withAlpha(palette.outline, 0.5),
        backgroundColor: palette.surfaceHighest,
      }}
    >
      {lines.map((line, i) => (
        <T key={i} as={i ? "note" : "label"} numberOfLines={2} style={{ textAlign: "center", color: palette.onSurface }}>
          {line}
        </T>
      ))}
    </View>
  );
}

/** Less, the value, more; with `slider` a slider too. */
export function Stepper({ label, value, min, max, step, show = String, say = show, onChange, slider = false }) {
  const set = (v) => onChange(Math.round(Math.min(max, Math.max(min, v)) / step) * step);
  return (
    <View>
      <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
        <T as="label" style={{ flexGrow: 1 }}>
          {label}
        </T>
        <View style={{ flexDirection: "row", alignItems: "center", marginRight: -12 }}>
          <IconButton icon="remove" label={`Less: ${label.toLowerCase()}`} disabled={value <= min + 1e-6} onPress={() => set(value - step)} />
          <T as="strong" accessibilityLiveRegion="polite" accessibilityLabel={say(value)} style={{ minWidth: 72, textAlign: "center" }}>
            {show(value)}
          </T>
          <IconButton icon="add" label={`More: ${label.toLowerCase()}`} disabled={value >= max - 1e-6} onPress={() => set(value + step)} />
        </View>
      </View>
      {slider ? <Slider label={label} value={value} min={min} max={max} step={(v, n) => v + n * step} valueText={say(value)} onSlide={set} onDone={set} /> : null}
    </View>
  );
}

/** Two or three parts of one panel. tabs: [{ id, label }] */
export function Tabs({ label, tabs, value, onChange }) {
  const palette = usePalette();
  const refs = useRef({});
  const go = (e) => {
    const dir = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!dir) return spacePress(() => {})?.(e);
    e.preventDefault();
    e.stopPropagation();
    const next = tabs[(tabs.findIndex((t) => t.id === value) + dir + tabs.length) % tabs.length].id;
    onChange(next);
    return refs.current[next]?.focus?.();
  };
  return (
    <View accessibilityRole="tablist" aria-label={label} style={{ flexDirection: "row", flexWrap: "wrap", columnGap: 4, marginBottom: 12, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: withAlpha(palette.outline, 0.6) }}>
      {tabs.map((t) => {
        const on = t.id === value;
        return (
          <Pressable
            key={t.id}
            ref={(el) => {
              refs.current[t.id] = el;
            }}
            onPress={() => onChange(t.id)}
            {...(web ? { onKeyDown: go, tabIndex: on ? 0 : -1 } : null)}
            accessibilityRole="tab"
            accessibilityState={{ selected: on }}
            aria-selected={on}
            style={{ minHeight: 48, justifyContent: "center", paddingHorizontal: 12, borderBottomWidth: 3, borderBottomColor: on ? palette.selectedLine : "transparent", marginBottom: -StyleSheet.hairlineWidth }}
          >
            <Text style={{ color: on ? palette.onSurface : palette.onSurfaceVariant, fontFamily: on ? palette.fonts.bodySemi : palette.fonts.bodyMedium, fontSize: 16, lineHeight: 22 }}>{t.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}
