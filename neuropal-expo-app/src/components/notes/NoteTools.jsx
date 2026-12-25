import { useState } from "react";
import { Pressable, StyleSheet, View } from "react-native";

import { usePalette } from "../../theme/ThemeProvider";
import { Button, Icon, IconButton, T, withAlpha } from "../primitives";
import { ColorPickerSheet } from "./ColorPickerSheet";

// The note's tools: below the page on a phone, beside it from 700. The second
// line belongs to the tool in hand.

const TOOLS = [
  { id: "type", icon: "text-fields", label: "Type" },
  { id: "pen", icon: "edit", label: "Pen" },
  { id: "highlighter", icon: "border-color", label: "Highlighter" },
  { id: "eraser", label: "Eraser" },
];
const WIDTHS = [
  { value: 2, name: "thin" },
  { value: 4, name: "medium" },
  { value: 8, name: "thick" },
];

/** The pens' colours, readable on this page. */
export const penColors = ({ dark, onSurface }, own) => [
  { id: "ink", name: "Ink", color: onSurface },
  { id: "blue", name: "Blue", color: dark ? "#7db4ff" : "#1f5fbf" },
  { id: "red", name: "Red", color: dark ? "#ff8a80" : "#b3261e" },
  { id: "green", name: "Green", color: dark ? "#7bd88f" : "#1e7b3a" },
  { id: "own", name: "Your own colour", color: own },
];

export function NoteTools({ beside, tool, onTool, colors, color, onColor, own, onOwn, width, onWidth, onUndo, onRedo, box, onAddText, onMove, onDeleteText }) {
  const palette = usePalette();
  const [picking, setPicking] = useState(false);
  const line = { flexDirection: beside ? "column" : "row", alignItems: "center", justifyContent: "center", flexWrap: "wrap" };
  const at = WIDTHS.findIndex((w) => w.value === width);
  const next = WIDTHS[(at + 1) % WIDTHS.length];

  let second = null;
  if (tool === "pen" || tool === "highlighter") {
    second = (
      <>
        {colors.map((c) => (
          <Swatch key={c.id} name={c.name} color={c.color} on={c.id === color} own={c.id === "own"} onPress={() => (c.id === "own" && color === "own" ? setPicking(true) : onColor(c.id))} />
        ))}
        <Pressable onPress={() => onWidth(next.value)} accessibilityRole="button" accessibilityLabel={`Thickness: ${WIDTHS[at].name}`} accessibilityHint={`Changes to ${next.name}`} style={{ width: 48, height: 48, alignItems: "center", justifyContent: "center" }}>
          <View style={{ width: 26, height: width, borderRadius: width / 2, backgroundColor: palette.onSurface, transform: [{ rotate: "-24deg" }] }} />
        </Pressable>
      </>
    );
  } else if (tool === "eraser") {
    second = beside ? null : <T as="note">Touch a line to take it away.</T>;
  } else if (box) {
    second = (
      <>
        <IconButton icon="arrow-back" label="Move left" onPress={() => onMove(-1, 0)} />
        <IconButton icon="arrow-upward" label="Move up" onPress={() => onMove(0, -1)} />
        <IconButton icon="arrow-downward" label="Move down" onPress={() => onMove(0, 1)} />
        <IconButton icon="arrow-forward" label="Move right" onPress={() => onMove(1, 0)} />
        <IconButton icon="delete-outline" label="Delete this text" onPress={onDeleteText} />
      </>
    );
  } else {
    second = beside ? <IconButton icon="post-add" label="Add text" onPress={onAddText} /> : <Button kind="plain" icon="post-add" label="Add text" onPress={onAddText} />;
  }

  return (
    <View
      style={[
        beside
          ? { flexDirection: "row", alignItems: "flex-start", paddingHorizontal: 4, borderRightWidth: StyleSheet.hairlineWidth }
          : { paddingHorizontal: 8, paddingVertical: 4, borderTopWidth: StyleSheet.hairlineWidth },
        { borderColor: withAlpha(palette.outline, 0.4), backgroundColor: palette.surface },
      ]}
    >
      {beside ? null : <View style={[line, { minHeight: 48 }]}>{second}</View>}
      <View style={line}>
        <View accessibilityRole="toolbar" aria-label="Tools" style={{ flexDirection: line.flexDirection }}>
          {TOOLS.map((t) => (
            <IconButton key={t.id} icon={t.icon} label={t.label} selected={tool === t.id} onPress={() => onTool(t.id)}>
              {t.icon ? null : <EraserPicture color={tool === t.id ? palette.selectedInk : palette.onSurface} />}
            </IconButton>
          ))}
        </View>
        <View style={{ width: 12, height: beside ? 8 : 0 }} />
        <IconButton icon="undo" label="Undo" disabled={!onUndo} onPress={onUndo} />
        <IconButton icon="redo" label="Redo" disabled={!onRedo} onPress={onRedo} />
      </View>
      {beside ? <View style={line}>{second}</View> : null}
      <ColorPickerSheet open={picking} color={own} onClose={() => setPicking(false)} onPick={onOwn} />
    </View>
  );
}

// The icon font has none.
function EraserPicture({ color }) {
  return (
    <View style={{ width: 24, height: 14, borderRadius: 4, borderWidth: 2, borderColor: color, overflow: "hidden", transform: [{ rotate: "-40deg" }] }}>
      <View style={{ width: 8, flex: 1, backgroundColor: color }} />
    </View>
  );
}

function Swatch({ name, color, on, own, onPress }) {
  const palette = usePalette();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={name}
      accessibilityState={{ selected: on }}
      accessibilityHint={own && on ? "Choose another colour" : undefined}
      style={{ width: 48, height: 48, alignItems: "center", justifyContent: "center" }}
    >
      <View style={{ width: 38, height: 38, borderRadius: 19, alignItems: "center", justifyContent: "center", borderWidth: 2.5, borderColor: on ? palette.onSurface : "transparent" }}>
        <View style={{ width: 26, height: 26, borderRadius: 13, alignItems: "center", justifyContent: "center", backgroundColor: color, borderWidth: 1, borderColor: withAlpha(palette.onSurface, 0.35) }}>
          {own ? <Icon name="palette" size={16} color="#000000" /> : null}
        </View>
      </View>
    </Pressable>
  );
}
