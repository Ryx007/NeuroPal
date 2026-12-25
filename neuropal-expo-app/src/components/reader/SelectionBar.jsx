import { useNavigation } from "@react-navigation/native";
import { useState } from "react";
import { Pressable, View } from "react-native";
import { useDispatch } from "react-redux";

import { HIGHLIGHTS } from "../../reader-core/index";
import { canLookUp, canShare, lookUp, shareText } from "../../reader/device";
import { addNote } from "../../store/slices/notesSlice";
import { usePalette } from "../../theme/ThemeProvider";
import { Icon, Row, Rows, T, withAlpha } from "../primitives";
import { usePageColours, useReader, useReading } from "./useReader";

// The bar above selected words (below them when there is no room): four colours,
// Note, Ask, Copy, More. The same bar opens on a highlight, with its colour
// ticked, its note, and Remove.

export function SelectionBar({ width, height }) {
  const s = useReading((x) => (x.panel === "note" || x.skim || !x.selection?.box ? null : x.selection));
  return s ? <Bar key={`${s.start}-${s.end}-${s.mark}`} s={s} width={width} height={height} /> : null;
}

const GAP = 10;
/** A finger still holds the handles under the words. */
const HANDLES = 34;

function Bar({ s, width, height }) {
  const r = useReader();
  const palette = usePalette();
  const navigation = useNavigation();
  const dispatch = useDispatch();
  const [size, setSize] = useState(null);
  const [more, setMore] = useState(false);
  const mark = useReading((x) => (s.mark ? x.marks.find((a) => a.id === s.mark) : undefined));

  // Never over the words: above the first line, else below the last. Only a
  // selection as high as the screen leaves no such place: then at the edge with
  // more room.
  let at = { left: 8, top: 8, opacity: 0 };
  if (size) {
    const over = s.box.top - size.height - GAP;
    const under = [HANDLES, GAP].map((gap) => s.box.bottom + gap).find((y) => y + size.height <= height - 8);
    const edge = s.box.top > height - s.box.bottom ? 8 : height - size.height - 8;
    at = {
      left: Math.min(width - size.width - 8, Math.max(8, (s.box.left + s.box.right) / 2 - size.width / 2)),
      top: over >= 8 ? over : (under ?? edge),
      opacity: 1,
    };
  }
  const leave = (then) => () => {
    r.dropSelection();
    then();
  };
  const writeAbout = leave(() => {
    const { payload: note } = dispatch(
      addNote({
        title: `${r.state.doc?.title ?? "Document"}: note`,
        blocks: [{ id: "b-quote", type: "text", x: 16, y: 16, w: -1, content: `> ${s.text.slice(0, 600)}\n\n` }],
        documentId: r.id,
        anchor: { wordStart: s.start, wordEnd: s.end, page: r.label(s.start) ?? undefined },
      })
    );
    navigation.navigate("Note", { id: note.id });
  });

  return (
    <View
      accessibilityRole="toolbar"
      accessibilityLabel={s.mark ? "Highlight" : "Selected words"}
      onLayout={(e) => setSize({ width: e.nativeEvent.layout.width, height: e.nativeEvent.layout.height })}
      style={{
        position: "absolute",
        ...at,
        maxWidth: Math.min(380, width - 16),
        paddingHorizontal: 6,
        borderRadius: palette.skin === "signal" ? palette.shape.radiusMedium : 20,
        borderWidth: 1,
        borderColor: palette.control,
        backgroundColor: palette.surfaceHigh,
      }}
    >
      {mark?.note ? (
        <Pressable onPress={() => r.editNote()} accessibilityRole="button" accessibilityLabel={`Edit the note: ${mark.note}`} style={{ minHeight: 48, justifyContent: "center", paddingHorizontal: 10, paddingVertical: 6 }}>
          <T as="body" numberOfLines={3}>
            {mark.note}
          </T>
        </Pressable>
      ) : null}
      <View style={{ flexDirection: "row", flexWrap: "wrap", justifyContent: "center" }}>
        {HIGHLIGHTS.map((h) => (
          <Colour key={h.name} colour={h} on={mark ? mark.color === h.name : false} known={Boolean(mark)} onPress={() => r.highlight(h.name)} />
        ))}
      </View>
      <View style={{ flexDirection: "row", flexWrap: "wrap", justifyContent: "center" }}>
        <Action icon="edit-note" label="Note" onPress={() => r.editNote()} />
        <Action icon="forum" label="Ask" onPress={leave(() => r.askAbout(s.text))} />
        <Action icon="content-copy" label="Copy" onPress={() => r.copySelection()} />
        {s.mark ? <Action icon="delete-outline" label="Remove" onPress={() => r.remove(s.mark)} /> : null}
        <Action icon={more ? "expand-less" : "more-horiz"} label={more ? "Less" : "More"} onPress={() => setMore(!more)} expanded={more} />
      </View>
      {more ? (
        <Rows style={{ paddingHorizontal: 10 }}>
          <Row icon="headphones" title="Read from here" chevron={false} onPress={leave(() => r.listen(s.start))} />
          <Row
            icon="search"
            title="Search in this document"
            chevron={false}
            onPress={leave(() => {
              r.find(s.text.split(/\s+/).slice(0, 12).join(" "));
              r.open("search");
            })}
          />
          <Row icon="draw" title="Write about it in Notes" chevron={false} onPress={writeAbout} />
          {canLookUp ? <Row icon="translate" title="Look up" chevron={false} onPress={leave(() => lookUp(s.text))} /> : null}
          {canShare ? <Row icon="share" title="Share" chevron={false} onPress={leave(() => shareText(s.text))} /> : null}
        </Rows>
      ) : null}
    </View>
  );
}

/** One highlight colour as it looks on the page, its name for screen readers, a tick when it is the one. */
export function Colour({ colour, on, known = true, onPress }) {
  const palette = usePalette();
  const { dark } = usePageColours();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={colour.label}
      accessibilityState={known ? { selected: on } : undefined}
      style={{ width: 52, height: 48, alignItems: "center", justifyContent: "center" }}
    >
      <Dot colour={colour} dark={dark} size={30} ring={on ? palette.onSurface : null}>
        {on ? <Icon name="check" size={20} color={dark ? "#FFFFFF" : "#1A1A1A"} /> : null}
      </Dot>
    </Pressable>
  );
}

export function Dot({ colour, dark, size = 16, ring = null, children }) {
  return (
    <View style={{ width: size, height: size, borderRadius: size / 2, alignItems: "center", justifyContent: "center", borderWidth: ring ? 2.5 : 1.5, borderColor: ring || (dark ? colour.inkDark : colour.ink), backgroundColor: dark ? colour.dark : colour.light }}>
      {children}
    </View>
  );
}

function Action({ icon, label, onPress, expanded }) {
  const palette = usePalette();
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={expanded === undefined ? undefined : { expanded }}
      style={({ pressed }) => ({ minWidth: 62, minHeight: 56, alignItems: "center", justifyContent: "center", gap: 2, paddingHorizontal: 6, borderRadius: 12, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.08) : "transparent" })}
    >
      <Icon name={icon} size={22} color={palette.onSurface} />
      <T as="note" style={{ fontSize: 13, lineHeight: 17, color: palette.onSurface }}>
        {label}
      </T>
    </Pressable>
  );
}
