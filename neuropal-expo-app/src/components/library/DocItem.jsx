import { memo } from "react";
import { View } from "react-native";

import { docFacts } from "../../reader/words";
import { usePalette } from "../../theme/ThemeProvider";
import { Button, Icon, IconButton, Press, Progress, T, withAlpha } from "../primitives";
import { DocCover } from "./DocCover";

// One document, as a cover or as a row. A tap opens it, press and hold (or ⋯)
// shows what else can be done; while several are being chosen a tap ticks it.
// Memoised: a list that is asked for again draws only what changed.

function useParts({ doc, wpm, chosen, saved, onOpen, onMenu, onChoose }) {
  const facts = docFacts(doc, wpm);
  const choosing = chosen !== null;
  return {
    facts,
    choosing,
    press: {
      onPress: () => (choosing ? onChoose(doc.id) : onOpen(doc)),
      onLongPress: () => (choosing ? onChoose(doc.id) : onMenu(doc)),
      accessibilityRole: choosing ? "checkbox" : "button",
      accessibilityState: choosing ? { checked: chosen } : undefined,
      "aria-checked": choosing ? chosen : undefined,
      accessibilityLabel: [doc.title, facts.author, facts.failed || facts.line, saved === "pinned" ? "kept on this device" : ""].filter(Boolean).join(", "),
    },
  };
}

export const CoverItem = memo(function CoverItem({ doc, wpm, width, chosen, saved, onOpen, onMenu, onChoose, onRetry }) {
  const palette = usePalette();
  const { facts, choosing, press } = useParts({ doc, wpm, chosen, saved, onOpen, onMenu, onChoose });
  return (
    <View style={{ width }}>
      <Press {...press} style={({ pressed }) => ({ borderRadius: 10, opacity: pressed ? 0.85 : 1 })}>
        <View style={{ opacity: facts.preparing || facts.failed ? 0.45 : 1 }}>
          <DocCover doc={doc} width={width} />
        </View>
        {choosing ? <Chosen on={chosen} /> : null}
        {facts.read > 0 && !facts.finished ? <Progress value={facts.read} style={{ marginTop: 8 }} /> : <View style={{ height: 12 }} />}
        <T as="strong" numberOfLines={2} style={{ marginTop: 6 }}>
          {doc.title}
        </T>
        {facts.author ? (
          <T as="note" numberOfLines={1}>
            {facts.author}
          </T>
        ) : null}
      </Press>
      <View style={{ flexDirection: "row", alignItems: "center", marginRight: -12 }}>
        {facts.finished ? <Icon name="check" size={18} style={{ marginRight: 4 }} /> : null}
        <T as="note" aria-hidden importantForAccessibility="no" numberOfLines={facts.failed ? 4 : 1} style={{ flex: 1, color: palette.onSurface }}>
          {facts.failed || facts.line}
        </T>
        {saved === "pinned" ? <Icon name="offline-pin" size={18} /> : null}
        {choosing ? <View style={{ width: 12, height: 48 }} /> : <IconButton icon="more-vert" size={20} label={`More: ${doc.title}`} onPress={() => onMenu(doc)} />}
      </View>
      {facts.failed && !choosing ? <Button kind="quiet" icon="refresh" label="Try again" accessibilityLabel={`Try again: ${doc.title}`} onPress={() => onRetry(doc)} /> : null}
    </View>
  );
});

export const RowItem = memo(function RowItem({ doc, wpm, chosen, saved, onOpen, onMenu, onChoose, onRetry }) {
  const palette = usePalette();
  const { facts, choosing, press } = useParts({ doc, wpm, chosen, saved, onOpen, onMenu, onChoose });
  return (
    <View style={{ flexDirection: "row", alignItems: "center" }}>
      <Press
        {...press}
        style={({ pressed }) => ({ flex: 1, flexDirection: "row", alignItems: "center", gap: 14, minHeight: 84, paddingVertical: 8, paddingHorizontal: 12, marginLeft: -12, borderRadius: 12, backgroundColor: chosen ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent" })}
      >
        <View style={{ opacity: facts.preparing || facts.failed ? 0.45 : 1 }}>
          <DocCover doc={doc} width={44} />
          {choosing ? <Chosen on={chosen} small /> : null}
        </View>
        <View style={{ flex: 1 }}>
          <T as="strong" numberOfLines={2}>
            {doc.title}
          </T>
          {facts.author ? (
            <T as="note" numberOfLines={1}>
              {facts.author}
            </T>
          ) : null}
          <View style={{ flexDirection: "row", alignItems: "center", gap: 4 }}>
            {facts.finished ? <Icon name="check" size={18} /> : null}
            <T as="note" style={{ flexShrink: 1, color: palette.onSurface }}>
              {facts.failed || facts.line}
            </T>
            {saved === "pinned" ? <Icon name="offline-pin" size={18} /> : null}
          </View>
        </View>
      </Press>
      {facts.failed && !choosing ? <IconButton icon="refresh" label={`Try again: ${doc.title}`} onPress={() => onRetry(doc)} /> : null}
      {choosing ? null : <IconButton icon="more-vert" size={20} label={`More: ${doc.title}`} onPress={() => onMenu(doc)} style={{ marginRight: -12 }} />}
    </View>
  );
});

/** A tick in the corner of the cover: a shape, not only a colour. */
function Chosen({ on, small = false }) {
  const palette = usePalette();
  const size = small ? 24 : 32;
  return (
    <View pointerEvents="none" style={{ position: "absolute", top: small ? 4 : 8, left: small ? 4 : 8, width: size, height: size, borderRadius: size / 2, alignItems: "center", justifyContent: "center", borderWidth: 2, borderColor: on ? palette.selectedInk : palette.onSurface, backgroundColor: on ? palette.selected : palette.surface }}>
      {on ? <Icon name="check" size={size - 10} color={palette.selectedInk} /> : null}
    </View>
  );
}
