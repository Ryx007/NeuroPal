import { useEffect, useRef, useState } from "react";
import { FlatList, Pressable, Text, View } from "react-native";

import { pageLabelAt } from "../../reader-core/index";
import { looksLikeOwnCrisis } from "../../services/crisis";
import { usePalette } from "../../theme/ThemeProvider";
import { CrisisAnswer } from "../calm/HelpLines";
import { Field, IconButton, T, withAlpha } from "../primitives";
import { useReader, useReading } from "./useReader";

// Search in this document. The words and the list stay while the reader is open
// (they are the session's, not this panel's).
export function SearchPanel({ onGo }) {
  const r = useReader();
  const palette = usePalette();
  const search = useReading((s) => s.search);
  const book = useReading((s) => s.book);
  const [text, setText] = useState(search.query);
  const timer = useRef(null);
  const list = useRef(null);
  useEffect(() => () => clearTimeout(timer.current), []);
  if (!book) return null;

  const look = (q, ms) => {
    setText(q);
    clearTimeout(timer.current);
    timer.current = setTimeout(() => r.find(q), ms);
  };
  const { hits } = search;
  const start = Math.max(0, search.at - 2);
  return (
    <View style={{ flexShrink: 1, flexGrow: 1, paddingHorizontal: 20 }}>
      <Field
        label="Words to look for"
        hideLabel
        placeholder="Words to look for"
        value={text}
        onChangeText={(q) => look(q, book.kind === "epub" ? 500 : 250)}
        onSubmitEditing={() => look(text, 0)}
        returnKeyType="search"
        autoCorrect={false}
        autoCapitalize="none"
        autoFocus={!hits}
        maxLength={200}
        trailing={text ? <IconButton icon="close" size={20} label="Clear the search" onPress={() => look("", 0)} /> : null}
      />
      {looksLikeOwnCrisis(text) ? <CrisisAnswer reply="" style={{ marginTop: 16 }} /> : null}
      {search.error ? (
        <T accessibilityRole="alert" style={{ marginTop: 16 }}>
          {search.error}
        </T>
      ) : null}
      {hits && !search.busy ? (
        <T as="note" style={{ marginTop: 12 }}>
          {hits.length === 0 ? "Nothing found. Fewer or shorter words find more." : `${hits.length}${search.more ? " or more" : ""} ${hits.length === 1 ? "place" : "places"}`}
        </T>
      ) : null}
      {hits?.length ? (
        <FlatList
          ref={list}
          data={hits}
          keyExtractor={(h) => String(h.start)}
          keyboardShouldPersistTaps="handled"
          initialNumToRender={start + 12}
          onLayout={() => start > 0 && requestAnimationFrame(() => list.current?.scrollToIndex({ index: start, animated: false }))}
          onScrollToIndexFailed={() => {}}
          style={{ flexShrink: 1, marginTop: 4, marginHorizontal: -12, opacity: search.busy ? 0.6 : 1 }}
          contentContainerStyle={{ paddingBottom: 24 }}
          renderItem={({ item: h, index }) => {
            const chapter = book.hasChapters ? book.chapterTitle(h.start) : "";
            const on = index === search.at;
            return (
              <Pressable
                onPress={() => {
                  r.openHit(index);
                  onGo();
                }}
                accessibilityRole="button"
                accessibilityState={{ selected: on }}
                style={({ pressed }) => ({ minHeight: 56, paddingVertical: 10, paddingHorizontal: 12, borderRadius: 12, backgroundColor: on ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent" })}
              >
                <T style={{ color: on ? palette.selectedInk : palette.onSurface }}>
                  {`${h.before} `}
                  <Text style={{ fontFamily: palette.fonts.bodyBold }}>{h.match}</Text>
                  {` ${h.after}`}
                </T>
                <T as="note" style={{ marginTop: 2, color: on ? palette.selectedInk : palette.onSurfaceVariant }}>{`${chapter ? `${chapter}, ` : ""}page ${pageLabelAt(book.timeline, book.pages, h.start)}`}</T>
              </Pressable>
            );
          }}
        />
      ) : null}
    </View>
  );
}
