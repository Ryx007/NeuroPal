import MaterialIcons from "@expo/vector-icons/MaterialIcons";
import { Children, forwardRef, useState } from "react";
import { Platform, Pressable, StyleSheet, Text, TextInput, View } from "react-native";

import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";

// The one set of parts every screen is made of (docs/DESIGN.md). They read the
// skin from the palette: Signal is flat with hard edges and an offset shadow,
// Classic is soft glass. Sizes grow with the phone's text size and wrap; nothing
// has a fixed height.

/** A colour with an alpha ("#RRGGBB" or "rgba(…)", which stays as it is). */
export function withAlpha(color, alpha) {
  if (!color || !color.startsWith("#")) return color;
  const hex = color.length === 4 ? [...color.slice(1)].map((c) => c + c).join("") : color.slice(1);
  const n = parseInt(hex.slice(0, 6), 16);
  return `rgba(${(n >> 16) & 255},${(n >> 8) & 255},${n & 255},${alpha})`;
}

export function Icon({ name, size = 24, color, style }) {
  const palette = usePalette();
  return <MaterialIcons name={name} size={size} color={color || palette.onSurfaceVariant} style={style} importantForAccessibility="no" aria-hidden />;
}

// ---- words -------------------------------------------------------------------

const TEXT = {
  page: { fontSize: 28, lineHeight: 34, face: "displaySemi", heading: 1 },
  section: { fontSize: 19, lineHeight: 26, face: "displaySemi", heading: 2 },
  title: { fontSize: 17, lineHeight: 24, face: "bodySemi" },
  body: { fontSize: 16, lineHeight: 24, face: "body" },
  strong: { fontSize: 16, lineHeight: 24, face: "bodySemi" },
  note: { fontSize: 14, lineHeight: 20, face: "body", dim: true },
  label: { fontSize: 14, lineHeight: 20, face: "bodySemi" },
};

const inkOf = (palette, tone) =>
  ({ dim: palette.onSurfaceVariant, accent: palette.accentText, error: palette.error, calm: palette.calm, selected: palette.selectedInk })[tone] || palette.onSurface;

/** Text in one of the sizes: page, section, title, body, strong, note, label. */
export const T = forwardRef(function T({ as = "body", tone, style, children, ...rest }, ref) {
  const palette = usePalette();
  const { width } = useLayout();
  const { face, dim, heading, ...size } = TEXT[as];
  const large = as === "page" && width >= 1024 ? { fontSize: 34, lineHeight: 40 } : null;
  return (
    <Text
      ref={ref}
      accessibilityRole={heading ? "header" : undefined}
      aria-level={heading}
      {...rest}
      style={[size, large, { fontFamily: palette.fonts[face], color: inkOf(palette, tone || (dim ? "dim" : null)) }, style]}
    >
      {children}
    </Text>
  );
});

// ---- things to press -----------------------------------------------------------

const focusRing = Platform.OS === "web" ? { outlineOffset: 2 } : null;

/**
 * kind "main": the one thing to do next on a screen. "quiet": any other button.
 * "plain": only words. `tone="calm"` for the calming steps.
 */
export const Button = forwardRef(function Button({ label, icon, kind = "main", tone, onPress, disabled = false, busy = false, wide = false, accessibilityLabel, accessibilityHint, style }, ref) {
  const palette = usePalette();
  const [down, setDown] = useState(false);
  const signal = palette.skin === "signal";
  const calm = tone === "calm";
  const main = kind === "main";
  const fill = main ? (calm ? palette.calm : palette.accentFill) : "transparent";
  const ink = main ? (calm ? palette.calmInk : palette.accentInk) : calm ? palette.calm : tone === "error" ? palette.error : kind === "plain" ? palette.accentText : palette.onSurface;
  const radius = signal ? palette.shape.radiusControl : 26;
  const shadow = main && signal && !calm ? palette.shape.shadow : 0;
  const off = disabled || busy;

  return (
    <Pressable
      ref={ref}
      onPress={onPress}
      onPressIn={() => setDown(true)}
      onPressOut={() => setDown(false)}
      disabled={off}
      accessibilityRole="button"
      accessibilityLabel={accessibilityLabel || label}
      accessibilityHint={accessibilityHint}
      accessibilityState={{ disabled: off, busy }}
      style={[{ alignSelf: wide ? "stretch" : "flex-start", maxWidth: "100%", opacity: off ? 0.5 : 1, marginRight: shadow, marginBottom: shadow, marginLeft: kind === "plain" ? -4 : 0 }, focusRing, style]}
    >
      {shadow ? <View pointerEvents="none" style={[StyleSheet.absoluteFill, { transform: [{ translateX: shadow }, { translateY: shadow }], borderRadius: radius, backgroundColor: palette.accentDeep }]} /> : null}
      <View
        style={{
          minHeight: 48,
          paddingHorizontal: kind === "plain" ? 4 : 20,
          paddingVertical: 10,
          flexDirection: "row",
          alignItems: "center",
          justifyContent: kind === "plain" ? "flex-start" : "center",
          gap: 8,
          borderRadius: radius,
          borderWidth: kind === "quiet" ? 1.5 : signal && main ? 1.5 : 0,
          borderColor: kind === "quiet" ? (calm ? palette.calm : palette.control) : palette.shadowColor,
          backgroundColor: down && !main ? withAlpha(ink, 0.12) : fill,
          opacity: down && main && !shadow ? 0.86 : 1,
          transform: down && shadow ? [{ translateX: shadow }, { translateY: shadow }] : [],
        }}
      >
        {icon ? <Icon name={icon} size={20} color={ink} /> : null}
        <Text style={{ flexShrink: 1, textAlign: kind === "plain" ? "left" : "center", color: ink, fontFamily: palette.fonts.bodySemi, fontSize: 16, lineHeight: 22 }}>{label}</Text>
      </View>
    </Pressable>
  );
});

/** A 48 px button that is only a picture (an icon, or `children`); `label` is what it is called. */
export const IconButton = forwardRef(function IconButton({ icon, label, onPress, color, size = 24, disabled = false, selected, fill, style, children }, ref) {
  const palette = usePalette();
  return (
    <Pressable
      ref={ref}
      onPress={onPress}
      disabled={disabled}
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={{ disabled, ...(selected === undefined ? null : { selected }) }}
      style={({ pressed }) => [
        {
          width: 48,
          height: 48,
          alignItems: "center",
          justifyContent: "center",
          borderRadius: palette.skin === "signal" ? palette.shape.radiusControl : 24,
          backgroundColor: fill || (selected ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.1) : "transparent"),
          opacity: disabled ? 0.4 : pressed && fill ? 0.86 : 1,
        },
        style,
      ]}
    >
      {children || <Icon name={icon} size={size} color={color || (selected ? palette.selectedInk : palette.onSurface)} />}
    </Pressable>
  );
});

// ---- boxes and rows ------------------------------------------------------------

/** The raised panel, at most one on a screen: a thing you can pick up. */
export function Panel({ children, style }) {
  const palette = usePalette();
  if (palette.skin === "signal") {
    const { shadow, border, radius } = palette.shape;
    return (
      <View style={[{ marginRight: shadow, marginBottom: shadow }, style]}>
        {shadow ? <View pointerEvents="none" style={[StyleSheet.absoluteFill, { transform: [{ translateX: shadow }, { translateY: shadow }], borderRadius: radius, backgroundColor: palette.shadowColor }]} /> : null}
        <View style={{ flexGrow: 1, padding: 20, borderRadius: radius, borderWidth: Math.max(1, border), borderColor: palette.line, backgroundColor: palette.surfaceContainer }}>{children}</View>
      </View>
    );
  }
  return (
    <View
      style={[
        {
          padding: 20,
          borderRadius: 24,
          borderWidth: 1,
          borderColor: withAlpha(palette.dark ? "#FFFFFF" : "#000000", 0.08),
          backgroundColor: palette.surfaceContainer,
          shadowColor: "#000000",
          shadowOpacity: palette.dark ? 0.3 : 0.1,
          shadowRadius: 24,
          shadowOffset: { width: 0, height: 10 },
          elevation: 3,
        },
        style,
      ]}
    >
      {children}
    </View>
  );
}

/** One part of a page: its title, at most one plain action beside it, space above. */
export function Section({ title, action, children, style, first = false }) {
  return (
    <View style={[{ marginTop: first ? 0 : 32 }, style]}>
      {title || action ? (
        <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12, marginBottom: 8 }}>
          {title ? (
            <T as="section" style={{ flexGrow: 1, flexShrink: 1 }}>
              {title}
            </T>
          ) : null}
          {action ? <Button kind="plain" label={action.label} accessibilityLabel={action.accessibilityLabel} onPress={action.onPress} /> : null}
        </View>
      ) : null}
      {children}
    </View>
  );
}

/** Rows with hairlines between them. */
export function Rows({ children, style }) {
  const palette = usePalette();
  const items = Children.toArray(children).filter(Boolean);
  return (
    <View style={style}>
      {items.map((child, i) => (
        <View key={child.key ?? i} style={i ? { borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(palette.outline, 0.55) } : null}>
          {child}
        </View>
      ))}
    </View>
  );
}

/**
 * One row: `icon` or `left`, a title with an optional second line, a value or
 * `right`. With `onPress` the whole row is the button.
 */
export function Row({ icon, left, title, note, value, right, onPress, selected = false, disabled = false, accessibilityLabel, accessibilityHint, chevron = Boolean(onPress) && !right, tone }) {
  const palette = usePalette();
  const { big } = useLayout();
  const ink = selected ? palette.selectedInk : inkOf(palette, tone);
  const inside = (
    <>
      {left || (icon ? <Icon name={icon} size={24} color={selected ? ink : tone ? ink : undefined} /> : null)}
      <View style={{ flex: 1, flexDirection: big ? "column" : "row", alignItems: big ? "flex-start" : "center", columnGap: 12 }}>
        <View style={{ flexShrink: 1, flexGrow: 1 }}>
          <Text style={{ color: ink, fontFamily: palette.fonts.bodyMedium, fontSize: 16, lineHeight: 22 }}>{title}</Text>
          {note ? <T as="note">{note}</T> : null}
        </View>
        {value ? <T as="note" style={{ textAlign: big ? "left" : "right", maxWidth: big ? undefined : "50%" }}>{value}</T> : null}
      </View>
      {chevron ? <Icon name="chevron-right" size={22} /> : null}
    </>
  );
  const box = { flexDirection: "row", alignItems: "center", gap: 14, minHeight: 56, paddingVertical: 8 };
  if (!onPress) {
    return (
      <View style={box}>
        {inside}
        {right}
      </View>
    );
  }
  const button = (
    <Pressable
      onPress={onPress}
      disabled={disabled}
      accessibilityRole="button"
      accessibilityLabel={accessibilityLabel || [title, note, value].filter(Boolean).join(", ")}
      accessibilityHint={accessibilityHint}
      accessibilityState={{ selected, disabled }}
      style={({ pressed }) => [
        box,
        right ? { flex: 1 } : null,
        { marginLeft: -12, marginRight: right ? 0 : -12, paddingHorizontal: 12, borderRadius: 12, backgroundColor: selected ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent", opacity: disabled ? 0.5 : 1 },
      ]}
    >
      {inside}
    </Pressable>
  );
  // A second button stands beside the row's own, not inside it.
  return right ? (
    <View style={{ flexDirection: "row", alignItems: "center" }}>
      {button}
      {right}
    </View>
  ) : (
    button
  );
}

// ---- choosing ------------------------------------------------------------------

/** A tick: 48 px, a box and a mark, never colour alone. */
export function Tick({ checked, onPress, label, disabled = false }) {
  const palette = usePalette();
  const signal = palette.skin === "signal";
  return (
    <Pressable
      onPress={onPress}
      disabled={disabled}
      accessibilityRole="checkbox"
      accessibilityState={{ checked, disabled }}
      aria-checked={checked}
      accessibilityLabel={label}
      style={{ width: 48, height: 48, alignItems: "center", justifyContent: "center", marginLeft: -11 }}
    >
      <View
        style={{
          width: 26,
          height: 26,
          alignItems: "center",
          justifyContent: "center",
          borderRadius: signal ? Math.min(7, palette.shape.radiusControl) : 9,
          borderWidth: 2,
          borderColor: checked ? palette.selectedLine : palette.control,
          backgroundColor: checked ? palette.selected : "transparent",
        }}
      >
        {checked ? <Icon name="check" size={18} color={palette.selectedInk} /> : null}
      </View>
    </Pressable>
  );
}

// react-native-web presses only buttons with Space; radios answer it too.
export const spacePress = (fn) =>
  Platform.OS === "web"
    ? (e) => {
        if (e.key !== " ") return;
        e.preventDefault();
        fn();
      }
    : undefined;

/** One of a few. options: [{ value, label, icon?, accessibilityLabel? }]. */
export function Choices({ label, value, options, onChange, hideLabel = false, style }) {
  const palette = usePalette();
  const signal = palette.skin === "signal";
  return (
    <View style={style}>
      {label && !hideLabel ? (
        <T as="label" style={{ marginBottom: 8 }}>
          {label}
        </T>
      ) : null}
      <View accessibilityRole="radiogroup" aria-label={label} style={{ flexDirection: "row", flexWrap: "wrap", gap: 8 }}>
        {options.map((o) => {
          const on = o.value === value;
          return (
            <Pressable
              key={String(o.value)}
              onPress={() => onChange(o.value)}
              onKeyDown={spacePress(() => onChange(o.value))}
              accessibilityRole="radio"
              accessibilityState={{ checked: on }}
              aria-checked={on}
              accessibilityLabel={o.accessibilityLabel || o.label}
              style={({ pressed }) => ({
                minHeight: 48,
                maxWidth: "100%",
                paddingHorizontal: 16,
                paddingVertical: 8,
                flexDirection: "row",
                alignItems: "center",
                gap: 6,
                borderRadius: signal ? palette.shape.radiusControl : 24,
                borderWidth: 1.5,
                borderColor: on ? palette.selectedLine : palette.control,
                backgroundColor: on ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent",
              })}
            >
              {on ? <Icon name="check" size={18} color={palette.selectedInk} /> : o.icon ? <Icon name={o.icon} size={18} /> : null}
              <Text style={{ flexShrink: 1, color: on ? palette.selectedInk : palette.onSurface, fontFamily: on ? palette.fonts.bodySemi : palette.fonts.bodyMedium, fontSize: 15, lineHeight: 21 }}>{o.label}</Text>
            </Pressable>
          );
        })}
      </View>
    </View>
  );
}

/** On or off: the whole row switches. */
export function Toggle({ title, note, value, onChange }) {
  const palette = usePalette();
  const round = (r) => (palette.skin === "signal" ? Math.min(r, palette.shape.radiusControl) : r);
  return (
    <Pressable
      onPress={() => onChange(!value)}
      onKeyDown={spacePress(() => onChange(!value))}
      accessibilityRole="switch"
      accessibilityState={{ checked: value }}
      aria-checked={value}
      accessibilityLabel={title}
      accessibilityHint={note}
      style={{ flexDirection: "row", alignItems: "center", gap: 14, minHeight: 56, paddingVertical: 8 }}
    >
      <View style={{ flex: 1 }}>
        <Text style={{ color: palette.onSurface, fontFamily: palette.fonts.bodyMedium, fontSize: 16, lineHeight: 22 }}>{title}</Text>
        {note ? <T as="note">{note}</T> : null}
      </View>
      {/* The row is the control; this only shows its state. */}
      <View
        pointerEvents="none"
        style={{
          width: 50,
          height: 30,
          padding: 4,
          alignItems: value ? "flex-end" : "flex-start",
          borderRadius: round(15),
          borderWidth: 2,
          borderColor: value ? palette.selectedLine : palette.control,
          backgroundColor: value ? palette.selectedLine : "transparent",
        }}
      >
        <View style={{ width: 18, height: 18, borderRadius: round(9), backgroundColor: value ? palette.surface : palette.control }} />
      </View>
    </Pressable>
  );
}

// ---- writing -------------------------------------------------------------------

/** A text field: its label above, what is wrong or a hint below. */
export const Field = forwardRef(function Field({ label, hideLabel = false, error, helper, trailing, style, inputStyle, multiline, ...input }, ref) {
  const palette = usePalette();
  const signal = palette.skin === "signal";
  const said = error || helper;
  const id = `field-${String(label).replace(/\W+/g, "-").toLowerCase()}`;
  return (
    <View style={style}>
      {hideLabel ? null : (
        <T as="label" style={{ marginBottom: 6 }}>
          {label}
        </T>
      )}
      <View
        style={{
          flexDirection: "row",
          alignItems: multiline ? "flex-end" : "center",
          minHeight: 52,
          borderRadius: signal ? palette.shape.radiusControl : 16,
          borderWidth: 1.5,
          borderColor: error ? palette.error : palette.control,
          backgroundColor: palette.surfaceLowest,
        }}
      >
        <TextInput
          ref={ref}
          multiline={multiline}
          accessibilityLabel={label}
          aria-invalid={error ? true : undefined}
          aria-describedby={said ? id : undefined}
          placeholderTextColor={palette.onSurfaceVariant}
          {...input}
          style={[
            { flex: 1, minWidth: 0, minHeight: 48, paddingHorizontal: 14, paddingVertical: 12, color: palette.onSurface, fontFamily: palette.fonts.body, fontSize: 16, lineHeight: 22 },
            Platform.OS === "web" ? { outlineStyle: "none" } : null,
            multiline ? { textAlignVertical: "top", minHeight: 96 } : null,
            inputStyle,
          ]}
        />
        {trailing}
      </View>
      {said ? (
        <T as="note" id={id} nativeID={id} tone={error ? "error" : "dim"} accessibilityLiveRegion={error ? "assertive" : "none"} style={{ marginTop: 6 }}>
          {said}
        </T>
      ) : null}
    </View>
  );
});

// ---- small things --------------------------------------------------------------

/** A thin line that fills up; its meaning is in `label`. */
export function Progress({ value, label, style }) {
  const palette = usePalette();
  const pct = Math.round(Math.max(0, Math.min(1, Number(value) || 0)) * 100);
  return (
    <View
      accessible={Boolean(label)}
      accessibilityRole={label ? "progressbar" : undefined}
      accessibilityLabel={label}
      accessibilityValue={label ? { min: 0, max: 100, now: pct } : undefined}
      importantForAccessibility={label ? "yes" : "no"}
      style={[{ height: 4, borderRadius: 2, overflow: "hidden", backgroundColor: withAlpha(palette.outline, 0.35) }, style]}
    >
      <View style={{ width: `${pct}%`, height: 4, borderRadius: 2, backgroundColor: palette.selectedLine }} />
    </View>
  );
}

/** Nothing here yet: what to do, with one button. */
export function Empty({ children, action }) {
  return (
    <View style={{ paddingVertical: 24, gap: 16, alignItems: "flex-start" }}>
      <T as="body" tone="dim">
        {children}
      </T>
      {action ? <Button kind={action.kind || "main"} icon={action.icon} label={action.label} onPress={action.onPress} /> : null}
    </View>
  );
}

// ---- for the reader's screens ----------------------------------------------------

/** The edge-to-edge bars of the reader: a plain surface with a line. */
export function GlassPanel({ children, style, radius = 24 }) {
  const palette = usePalette();
  return <View style={[{ borderRadius: radius, overflow: "hidden", borderWidth: radius ? 1 : 0, borderColor: palette.line, backgroundColor: palette.surfaceContainer }, style]}>{children}</View>;
}

export function SignalLabel({ children, style, color }) {
  const palette = usePalette();
  return <Text style={[{ color: color || palette.onSurfaceVariant, fontFamily: palette.fonts.bodySemi, fontSize: 13, lineHeight: 18 }, style]}>{children}</Text>;
}
