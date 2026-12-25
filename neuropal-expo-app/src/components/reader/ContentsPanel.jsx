import { memo, useMemo, useRef, useState } from "react";
import { FlatList, Platform, View } from "react-native";

import { HIGHLIGHTS, pageLabelAt } from "../../reader-core/index";
import { usePalette } from "../../theme/ThemeProvider";
import { shareText } from "../../utils/shareFile";
import { Button, Icon, IconButton, Press, Row, T, withAlpha } from "../primitives";
import { Tabs } from "./controls";
import { Colour, Dot } from "./SelectionBar";
import { usePageColours, useReader, useReading } from "./useReader";

// Contents: chapters, bookmarks, and highlights with their notes.

const TABS = [
  { id: "chapters", label: "Chapters" },
  { id: "bookmarks", label: "Bookmarks" },
  { id: "notes", label: "Notes" },
];
let lastTab = "chapters"; // the one that was open last, while the app runs

export function ContentsPanel({ onGo }) {
  const [tab, setTab] = useState(lastTab);
  const book = useReading((s) => s.book);
  if (!book) return null;
  const Part = { chapters: Chapters, bookmarks: Bookmarks, notes: Notes }[tab];
  return (
    <View style={{ flexShrink: 1, flexGrow: 1 }}>
      <View style={{ paddingHorizontal: 20 }}>
        <Tabs label="Contents" tabs={TABS} value={tab} onChange={(t) => setTab((lastTab = t))} />
      </View>
      <Part book={book} onGo={onGo} />
    </View>
  );
}

const INSIDE = { paddingHorizontal: 20, paddingBottom: 24 };

function Chapters({ book, onGo }) {
  const r = useReader();
  const rows = book.contents;
  const current = useReading((s) => {
    let hit = -1;
    rows.forEach((c, i) => {
      if (c.position !== null && c.position <= s.position) hit = i;
    });
    return hit;
  });
  // Read: the next chapter of its rank or above has begun.
  const read = useMemo(() => {
    const done = new Set();
    rows.forEach((c, i) => {
      const next = rows.findIndex((x, k) => k > i && x.depth <= c.depth && x.position !== null);
      if (next > 0 && next <= current) done.add(i);
    });
    return done;
  }, [rows, current]);
  const list = useRef(null);
  if (!book.hasChapters) return <T style={INSIDE}>This document has no chapters.</T>;
  const start = Math.max(0, current - 3);
  return (
    <FlatList
      ref={list}
      data={rows}
      keyExtractor={(_, i) => String(i)}
      initialNumToRender={Math.min(rows.length, start + 20)}
      onLayout={() => start > 0 && requestAnimationFrame(() => list.current?.scrollToIndex({ index: start, animated: false }))}
      onScrollToIndexFailed={() => {}}
      style={{ flexShrink: 1 }}
      contentContainerStyle={INSIDE}
      renderItem={({ item, index }) => (
        <Chapter
          row={item}
          here={index === current}
          read={read.has(index)}
          onPress={() => {
            r.go(item.position);
            onGo();
          }}
        />
      )}
    />
  );
}

const Chapter = memo(function Chapter({ row, here, read, onPress }) {
  const palette = usePalette();
  const ink = here ? palette.selectedInk : palette.onSurface;
  return (
    <Press
      onPress={onPress}
      disabled={row.position === null}
      accessibilityRole="button"
      accessibilityLabel={`${row.title}${row.page ? `, page ${row.page}` : ""}${here ? ", you are here" : read ? ", read" : ""}`}
      accessibilityState={{ selected: here, disabled: row.position === null }}
      style={({ pressed }) => ({
        flexDirection: "row",
        alignItems: "center",
        gap: 10,
        minHeight: 48,
        paddingVertical: 8,
        paddingRight: 12,
        paddingLeft: 12 + row.depth * 18,
        marginHorizontal: -12,
        borderRadius: 12,
        backgroundColor: here ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent",
      })}
    >
      <T as={row.depth ? "body" : "strong"} style={{ flex: 1, color: ink }}>
        {row.title}
      </T>
      {read ? <Icon name="check" size={18} /> : null}
      <T as="note" style={{ color: here ? ink : palette.onSurfaceVariant }}>
        {row.page}
      </T>
    </Press>
  );
});

const byPlace = (a, b) => a.wordStart - b.wordStart;

function Bookmarks({ book, onGo }) {
  const r = useReader();
  const marks = useReading((s) => s.marks);
  const items = marks.filter((a) => a.kind === "bookmark").sort(byPlace);
  if (!items.length) return <T style={INSIDE}>No bookmarks yet. The bookmark button above the page adds one, and so does a tap on the page’s top right corner.</T>;
  return (
    <FlatList
      data={items}
      keyExtractor={(a) => a.id}
      style={{ flexShrink: 1 }}
      contentContainerStyle={INSIDE}
      renderItem={({ item: a }) => {
        const page = a.page ?? pageLabelAt(book.timeline, book.pages, a.wordStart);
        return (
          <Row
            icon="bookmark"
            title={`Page ${page}`}
            note={a.excerpt || book.chapterTitle(a.wordStart)}
            onPress={() => {
              r.go(a.wordStart);
              onGo();
            }}
            right={<IconButton icon="delete-outline" label={`Remove the bookmark on page ${page}`} onPress={() => r.remove(a.id)} />}
          />
        );
      }}
    />
  );
}

function Notes({ book, onGo }) {
  const r = useReader();
  const { dark } = usePageColours();
  const marks = useReading((s) => s.marks);
  const [only, setOnly] = useState(null);
  if (!marks.length) return <T style={INSIDE}>No highlights yet. Press and hold a word on the page to colour it or to write a note.</T>;
  const all = marks.filter((a) => a.kind === "highlight").sort(byPlace);
  const used = HIGHLIGHTS.filter((h) => all.some((a) => a.color === h.name));
  const colour = used.some((h) => h.name === only) ? only : null;
  return (
    <FlatList
      data={colour ? all.filter((a) => a.color === colour) : all}
      keyExtractor={(a) => a.id}
      style={{ flexShrink: 1 }}
      contentContainerStyle={INSIDE}
      ListHeaderComponent={
        <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", justifyContent: "space-between", marginLeft: -11 }}>
          <View accessibilityLabel="Show one colour" style={{ flexDirection: "row", flexWrap: "wrap" }}>
            {used.length > 1 ? used.map((h) => <Colour key={h.name} colour={h} on={colour === h.name} onPress={() => setOnly(colour === h.name ? null : h.name)} />) : null}
          </View>
          <Button kind="plain" icon={Platform.OS === "web" ? "download" : "share"} label="Export" accessibilityLabel="Export highlights, notes and bookmarks as Markdown" onPress={() => shareText(r.notesMarkdown(), "text/markdown", `${book.title} - notes`, "md")} />
        </View>
      }
      ListEmptyComponent={<T>Only bookmarks here so far.</T>}
      renderItem={({ item: a }) => {
        const h = HIGHLIGHTS.find((x) => x.name === a.color);
        const page = a.page ?? pageLabelAt(book.timeline, book.pages, a.wordStart);
        return (
          <Row
            left={<Dot colour={h} dark={dark} />}
            title={a.excerpt}
            note={[a.note, `${h.label}, page ${page}`].filter(Boolean).join("\n")}
            onPress={() => {
              r.go(a.wordStart, { flash: [a.wordStart, a.wordEnd] });
              onGo();
            }}
            right={
              <View style={{ flexDirection: "row" }}>
                <IconButton icon="edit-note" label={a.note ? "Edit the note" : "Write a note"} onPress={() => r.openNote(a.id)} />
                <IconButton icon="delete-outline" label="Remove the highlight" onPress={() => r.remove(a.id)} />
              </View>
            }
          />
        );
      }}
    />
  );
}
