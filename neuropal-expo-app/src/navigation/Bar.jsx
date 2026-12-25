import { useEffect, useState } from "react";
import { StyleSheet, Text, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useSelector } from "react-redux";

import { openCalm } from "../components/calm/calm";
import { Pal } from "../components/pal/Pal";
import { minutesLeft } from "../components/pal/sitControl";
import { Icon, Press, T, withAlpha } from "../components/primitives";
import { BAR, BAR_SLIM, RAIL, SIDEBAR, useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";

// The way around: Home, Library, Pal, Settings, and Calm, always last and always
// there. A bar below on a phone, a rail with words from 700, a sidebar from 1100.

const PLACES = [
  { route: "Home", label: "Home", icon: "home" },
  { route: "Library", label: "Library", icon: "menu-book" },
  { route: "Pal", label: "Pal" },
  { route: "Settings", label: "Settings", icon: "tune" },
];
// Which place a page belongs to: its item stays marked there.
const PART_OF = { Day: "Home", Focus: "Home", Notes: "Home", Viz: "Home", Sim: "Home", HomeArrange: "Home", PalBuilder: "Pal", Look: "Settings", Topic: "Settings" };
// These have the whole screen, with Calm in a corner of their own.
export const ALONE = new Set(["Reader", "Note"]);

// While Pal sits with you, his item shows how long.
function usePalLabel() {
  const sit = useSelector((s) => s.pal.sit);
  const [now, setNow] = useState(() => Date.now());
  const running = Boolean(sit && !sit.endedAt);
  useEffect(() => {
    if (!running) return undefined;
    setNow(Date.now());
    const t = setInterval(() => setNow(Date.now()), 15000);
    return () => clearInterval(t);
  }, [running]);
  return running ? `${minutesLeft(sit, now)} min` : "Pal";
}

export function Bar({ state, navigation }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { phone, desktop, short } = useLayout();
  const pal = useSelector((s) => s.look.pal);
  const palLabel = usePalLabel();
  const route = state.routes[state.index];
  if (ALONE.has(route.name)) return null;
  const here = PART_OF[route.name] || route.name;

  const press = (place) => {
    const target = state.routes.find((r) => r.name === place.route);
    const event = navigation.emit({ type: "tabPress", target: target?.key, canPreventDefault: true });
    if (!event.defaultPrevented) navigation.navigate(place.route);
  };
  const line = { borderColor: withAlpha(palette.outline, 0.4) };
  const items = PLACES.map((place) => {
    const on = here === place.route;
    return (
      <Item
        key={place.route}
        label={place.route === "Pal" ? palLabel : place.label}
        accessibilityLabel={place.route === "Pal" && palLabel !== "Pal" ? `Pal, sitting with you, ${palLabel} left` : place.label}
        picture={place.icon ? <Icon name={place.icon} size={24} color={on ? palette.selectedInk : palette.onSurfaceVariant} /> : <Pal pal={pal} size={30} decorative />}
        on={on}
        onPress={() => press(place)}
      />
    );
  });
  const calm = <Item key="calm" label="Calm" accessibilityLabel="Calm: open the calming steps" picture={<Icon name="spa" size={24} color={palette.calm} />} ink={palette.calm} onPress={() => openCalm()} />;

  if (phone) {
    return (
      <View
        accessibilityRole="tablist"
        style={[
          { flexDirection: "row", minHeight: short ? BAR_SLIM : BAR, paddingBottom: insets.bottom, paddingLeft: insets.left + 4, paddingRight: insets.right + 4, borderTopWidth: StyleSheet.hairlineWidth, backgroundColor: palette.surface },
          line,
        ]}
      >
        {items}
        {calm}
      </View>
    );
  }
  return (
    <View
      accessibilityRole="tablist"
      style={[
        {
          width: (desktop ? SIDEBAR : RAIL) + insets.left,
          paddingLeft: insets.left + (desktop ? 12 : 0),
          paddingRight: desktop ? 12 : 0,
          paddingTop: insets.top + (short ? 4 : 16),
          paddingBottom: insets.bottom + (short ? 4 : 16),
          gap: short ? 0 : 4,
          borderRightWidth: StyleSheet.hairlineWidth,
          backgroundColor: palette.surface,
        },
        line,
      ]}
    >
      {desktop ? (
        <T as="section" accessibilityRole="none" style={{ paddingHorizontal: 14, paddingBottom: 20 }}>
          NeuroPal
        </T>
      ) : null}
      {items}
      <View style={{ flex: 1 }} />
      {calm}
    </View>
  );
}

function Item({ label, accessibilityLabel, picture, on = false, ink, onPress }) {
  const palette = usePalette();
  const { phone, desktop, short } = useLayout();
  const beside = desktop || (phone && short); // the word beside the picture
  const signal = palette.skin === "signal";
  const radius = signal ? palette.shape.radiusControl : 24;
  const color = ink || (on ? palette.selectedInk : palette.onSurface);
  return (
    <Press
      onPress={onPress}
      accessibilityRole="tab"
      accessibilityState={{ selected: on }}
      aria-selected={on}
      accessibilityLabel={accessibilityLabel}
      style={({ pressed }) => ({
        flex: phone ? 1 : undefined,
        minHeight: 48,
        flexDirection: beside ? "row" : "column",
        alignItems: "center",
        justifyContent: desktop ? "flex-start" : "center",
        gap: beside ? 10 : 2,
        paddingHorizontal: desktop ? 14 : 2,
        paddingVertical: phone && !short ? 6 : desktop ? 10 : short ? 2 : 8,
        borderRadius: radius,
        backgroundColor: beside && on ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent",
      })}
    >
      <View
        // Transparent, it would not exist on Android, and be made without its radius
        // once it is chosen: only what changed is told then.
        collapsable={false}
        style={{
          minWidth: beside ? 28 : 56,
          minHeight: 32,
          alignItems: "center",
          justifyContent: "center",
          borderRadius: signal ? Math.min(palette.shape.radiusControl, 16) : 16,
          backgroundColor: on && !beside ? palette.selected : "transparent",
        }}
      >
        {picture}
      </View>
      {/* The words grow with the text size as far as five of them fit side by side. */}
      <Text numberOfLines={1} maxFontSizeMultiplier={phone ? 1.25 : 1.4} style={{ color, fontFamily: on ? palette.fonts.bodyBold : palette.fonts.bodySemi, fontSize: desktop ? 16 : 13, lineHeight: desktop ? 22 : 18 }}>
        {label}
      </Text>
    </Press>
  );
}
