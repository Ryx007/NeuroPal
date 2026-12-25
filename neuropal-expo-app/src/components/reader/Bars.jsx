import { useState } from "react";
import { Pressable, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useSelector } from "react-redux";

import { useMinute } from "../../hooks/useMinute";
import { nextStatus, offsetOf, pageLabelAt, positionAt, statusText, WORDS_PER_PAGE } from "../../reader-core/index";
import { changeSettings } from "../../reader/settings";
import { useLayout } from "../../theme/layout";
import { usePalette } from "../../theme/ThemeProvider";
import { Icon, IconButton, T, withAlpha } from "../primitives";
import { Slider } from "./controls";
import { placeText, usePageColours, useReader, useReading, useSettings } from "./useReader";

// Everything that stands around the page: the bars (skim mode; always there for
// a screen reader), the quiet line and the Listen button of reading mode, the
// listen bar, and the small chips that lead back.

const height = (fn) => (e) => fn(Math.round(e.nativeEvent.layout.height));

// ---- above --------------------------------------------------------------------------

export function TopBar({ onBack, onHeight, style }) {
  const r = useReader();
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { short } = useLayout();
  const title = useReading((s) => s.doc?.title ?? "");
  const reading = useReading((s) => s.book !== null && s.original === null);
  const marked = useReading(() => r.bookmarked);
  return (
    <View
      onLayout={height(onHeight)}
      style={[
        { flexDirection: "row", alignItems: "center", minHeight: short ? 48 : 56, paddingTop: insets.top, paddingLeft: insets.left + 4, paddingRight: insets.right + 4, backgroundColor: palette.surfaceContainer, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: withAlpha(palette.outline, 0.5) },
        style,
      ]}
    >
      <IconButton icon="arrow-back" label="Back" onPress={onBack} />
      <T as="strong" accessibilityRole="header" numberOfLines={1} style={{ flex: 1, marginHorizontal: 4 }}>
        {title}
      </T>
      {reading ? (
        <>
          <IconButton icon="search" label="Search in this document" onPress={() => r.toggle("search")} />
          <IconButton icon="format-size" label="Display options" onPress={() => r.toggle("display")} />
          <IconButton icon={marked ? "bookmark" : "bookmark-border"} label={marked ? "Remove the bookmark" : "Bookmark this page"} onPress={() => r.bookmark()} />
        </>
      ) : null}
      <IconButton icon="more-vert" label="More" onPress={() => r.toggle("more")} />
    </View>
  );
}

// ---- the slider over the whole document ---------------------------------------------

/** The start of the page `by` pages away. */
function pageAway({ timeline: t, pages }, position, by) {
  const at = offsetOf(t, position);
  if (!pages.real) return positionAt(t, (Math.floor(at / WORDS_PER_PAGE) + by) * WORDS_PER_PAGE);
  let i = 0;
  while (i + 1 < pages.anchors.length && pages.anchors[i + 1].offset <= at) i += 1;
  return positionAt(t, pages.anchors[Math.min(pages.anchors.length - 1, Math.max(0, i + by))].offset);
}

function PageSlider({ book, style }) {
  const r = useReader();
  const t = book.timeline;
  const max = Math.max(1, t.total - 1);
  // A thousand steps are enough to see; a spoken word is none of them.
  const grain = Math.max(1, Math.floor(max / 1000));
  const here = useReading((s) => (offsetOf(t, s.position) >= max ? max : Math.floor(offsetOf(t, s.position) / grain) * grain));
  const back = useReading((s) => (s.back === null ? null : offsetOf(t, s.back)));
  const said = useReading((s) => placeText(book, s.position));
  return (
    <Slider
      label="Place in the document"
      value={here}
      max={max}
      valueText={said}
      mark={back}
      step={(_, by) => offsetOf(t, pageAway(book, r.state.position, by))}
      onDone={(v) => r.go(positionAt(t, Math.round(v)))}
      bubble={(v) => {
        const position = positionAt(t, Math.round(v));
        return [book.hasChapters ? book.chapterTitle(position) : "", `Page ${pageLabelAt(t, book.pages, position)}`].filter(Boolean);
      }}
      style={style}
    />
  );
}

// ---- below ----------------------------------------------------------------------------

/** Skim mode's panel: chapter and page, the slider, Contents, Listen. `turns`: buttons that turn the page, for a screen reader. */
export function SkimPanel({ book, onHeight, turns = false, style }) {
  const r = useReader();
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { short } = useLayout();
  const chapter = useReading((s) => (book.hasChapters ? book.chapterTitle(s.position) : ""));
  const page = useReading((s) => `${pageLabelAt(book.timeline, book.pages, s.position)} of ${book.pages.last}`);
  const listening = useReading((s) => s.voice.on);
  const atStart = useReading((s) => s.atStart);
  const contents = <IconButton icon="format-list-bulleted" label="Contents" onPress={() => r.toggle("contents")} />;
  const where = (
    <View style={{ flexDirection: "row", gap: 16, ...(short ? { maxWidth: "32%" } : null) }}>
      <T as="note" numberOfLines={1} style={{ flex: short ? undefined : 1, flexShrink: 1, color: palette.onSurface }}>
        {chapter}
      </T>
      <T as="note" numberOfLines={1} style={{ flexShrink: 0 }}>
        {page}
      </T>
    </View>
  );
  return (
    <View
      onLayout={height(onHeight)}
      style={[
        { paddingLeft: insets.left + 16, paddingRight: insets.right + 16, paddingTop: short ? 0 : 12, paddingBottom: insets.bottom + (short ? 0 : 8), backgroundColor: palette.surfaceContainer, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(palette.outline, 0.5) },
        style,
      ]}
    >
      {short ? null : where}
      {short ? null : <PageSlider book={book} />}
      <View style={{ flexDirection: "row", flexWrap: short ? "nowrap" : "wrap", alignItems: "center", justifyContent: "space-between", columnGap: 8, marginHorizontal: -8 }}>
        {contents}
        {short ? where : null}
        {short ? <PageSlider book={book} style={{ flex: 1 }} /> : null}
        {turns ? (
          <>
            <IconButton icon="chevron-left" label="Previous page" disabled={atStart} onPress={() => r.turn(-1)} />
            <IconButton icon="chevron-right" label="Next page" onPress={() => r.turn(1)} />
          </>
        ) : null}
        <BackChip />
        {listening ? <ListenControls /> : <ListenButton />}
      </View>
    </View>
  );
}

/**
 * Reading mode: one quiet line at the left, Listen at the right; the listen bar in
 * their place while there is a voice. The text is laid out above it, so no chip
 * may change its height: that would move the words under the reader's eyes.
 */
export function Zone({ book, onHeight }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const listening = useReading((s) => s.voice.on);
  const edges = { paddingBottom: insets.bottom, paddingLeft: insets.left, paddingRight: insets.right };
  return (
    <View pointerEvents="box-none" onLayout={height(onHeight)} style={{ position: "absolute", left: 0, right: 0, bottom: 0 }}>
      {listening ? (
        <View style={{ ...edges, minHeight: 64 + insets.bottom, alignItems: "center", backgroundColor: palette.surfaceContainer, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(palette.outline, 0.5) }}>
          <ListenControls />
        </View>
      ) : (
        <View pointerEvents="box-none" style={{ ...edges, minHeight: 64 + insets.bottom, paddingLeft: insets.left + 12, paddingRight: insets.right + 12, flexDirection: "row", alignItems: "center", gap: 8 }}>
          <StatusButton book={book} />
          <Chip />
          <ListenButton />
        </View>
      )}
    </View>
  );
}

const STATUS_WORDS = { page: "the page", chapter: "time left in the chapter", book: "time left in the book", percent: "the percentage", none: "nothing" };

function StatusButton({ book }) {
  const { dim } = usePageColours();
  const { status } = useSettings();
  const wpm = useSelector((s) => s.ui.wpm);
  // No chapters: "left in chapter" would only repeat "left in book".
  const mode = status === "chapter" && !book.hasChapters ? "book" : status;
  const text = useReading((s) => statusText(book.timeline, book.pages, s.position, wpm, mode));
  const full = useReading((s) => placeText(book, s.position));
  const following = nextStatus(mode);
  const next = following === "chapter" && !book.hasChapters ? nextStatus(following) : following;
  return (
    <Pressable
      onPress={() => changeSettings({ status: next })}
      accessibilityRole="button"
      accessibilityLabel={`${full}${text && mode !== "page" ? `. ${text}` : ""}`}
      accessibilityHint={`Shows ${STATUS_WORDS[next]} instead`}
      style={{ flex: 1, minWidth: 48, minHeight: 48, justifyContent: "center", paddingHorizontal: 8 }}
    >
      <T as="note" style={{ color: dim }}>
        {text}
      </T>
    </Pressable>
  );
}

function ListenButton() {
  const r = useReader();
  const palette = usePalette();
  return <IconButton icon="headphones" label="Listen" onPress={() => r.listen()} fill={palette.selected} color={palette.selectedInk} style={{ width: 52, height: 52, borderRadius: 26 }} />;
}

// ---- the listen bar ----------------------------------------------------------------------

function ListenControls() {
  const r = useReader();
  const palette = usePalette();
  const playing = useReading((s) => s.voice.playing || s.voice.loading);
  const away = useReading((s) => s.voice.away);
  const message = useReading((s) => s.voice.message);
  const pause = <IconButton icon={playing ? "pause" : "play-arrow"} size={30} label={playing ? "Pause" : "Go on reading aloud"} onPress={() => r.toggleListen()} fill={palette.selected} color={palette.selectedInk} style={{ width: 52, height: 52, borderRadius: 26, marginHorizontal: 4 }} />;
  return (
    <View accessibilityLabel="Read aloud" style={{ flexShrink: 1, maxWidth: 520 }}>
      {message ? (
        <T as="note" accessibilityRole="alert" tone="error" style={{ paddingTop: 10, paddingHorizontal: 16, textAlign: "center" }}>
          {message}
        </T>
      ) : null}
      <View>
        <View
          aria-hidden={away}
          importantForAccessibility={away ? "no-hide-descendants" : "auto"}
          pointerEvents={away ? "none" : "auto"}
          style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", justifyContent: "center", minHeight: 63, opacity: away ? 0 : 1 }}
        >
          <IconButton icon="skip-previous" label="Back a sentence" onPress={() => r.sentence(-1)} />
          {pause}
          <IconButton icon="skip-next" label="Forward a sentence" onPress={() => r.sentence(1)} />
          <SpeedButton />
          <SleepButton />
          <IconButton icon="tune" label="Voice options" onPress={() => r.toggle("voice")} />
        </View>
        {away ? (
          // Another page is on the screen than the one read: the way back stands in
          // the place of the buttons. They keep their room, so the bar keeps its height.
          <View style={[StyleSheet.absoluteFill, { flexDirection: "row", alignItems: "center", justifyContent: "center", gap: 8 }]}>
            {pause}
            <Pill label="Back to the voice" onPress={() => r.backToVoice()} />
          </View>
        ) : null}
      </View>
    </View>
  );
}

function SpeedButton() {
  const r = useReader();
  const wpm = useSelector((s) => s.ui.wpm);
  return (
    <Pressable onPress={() => r.toggle("speed")} accessibilityRole="button" accessibilityLabel={`Speed: ${wpm} words a minute`} style={{ minWidth: 64, minHeight: 48, justifyContent: "center", alignItems: "center", paddingHorizontal: 6 }}>
      <T as="strong" style={{ lineHeight: 20 }}>
        {wpm}
      </T>
      <T as="note" style={{ fontSize: 13, lineHeight: 16 }}>
        words/min
      </T>
    </Pressable>
  );
}

function SleepButton() {
  const r = useReader();
  const palette = usePalette();
  const sleep = useReading((s) => s.voice.sleep);
  const now = useMinute();
  const left = sleep?.kind === "time" ? Math.max(1, Math.ceil((sleep.until - now) / 60000)) : 0;
  return (
    <View>
      <IconButton
        icon="bedtime"
        label={!sleep ? "Sleep timer" : sleep.kind === "chapter" ? "Sleep timer: end of chapter" : `Sleep timer: ${left} minutes left`}
        onPress={() => r.toggle("sleep")}
        color={sleep ? palette.selectedInk : undefined}
      />
      {sleep ? (
        <View pointerEvents="none" style={{ position: "absolute", top: 2, right: 0, minWidth: 20, paddingHorizontal: 4, borderRadius: 10, backgroundColor: palette.selected }}>
          <T as="note" aria-hidden importantForAccessibility="no" maxFontSizeMultiplier={1.2} style={{ fontSize: 13, lineHeight: 18, textAlign: "center", color: palette.selectedInk }}>
            {sleep.kind === "chapter" ? "end" : left}
          </T>
        </View>
      ) : null}
    </View>
  );
}

// ---- chips: ways back ------------------------------------------------------------------------

function Pill({ label, onPress, close, onClose }) {
  const palette = usePalette();
  return (
    <View style={{ flexShrink: 1, flexDirection: "row", alignItems: "center", marginVertical: 4, borderRadius: 24, borderWidth: 1, borderColor: withAlpha(palette.outline, 0.6), backgroundColor: palette.surfaceHigh }}>
      <Pressable onPress={onPress} accessibilityRole="button" accessibilityLabel={label} style={{ flexShrink: 1, minHeight: 46, justifyContent: "center", paddingLeft: 16, paddingRight: close ? 4 : 16 }}>
        <T as="label" numberOfLines={1}>
          {label}
        </T>
      </Pressable>
      {close ? <IconButton icon="close" size={18} label={close} onPress={onClose} style={{ height: 46, width: 44 }} /> : null}
    </View>
  );
}

function BackChip() {
  const r = useReader();
  const page = useReading((s) => (s.back !== null && s.book ? pageLabelAt(s.book.timeline, s.book.pages, s.back) : null));
  return page === null ? null : <Pill label={`Back to page ${page}`} onPress={() => r.goBack()} close={`Forget page ${page}`} onClose={() => r.dropBack()} />;
}

/** One at a time: the way back, then the offer of a recap. */
function Chip() {
  const r = useReader();
  const which = useReading((s) => (s.back !== null ? "back" : s.offerRecap ? "recap" : null));
  if (which === "back") return <BackChip />;
  if (which === "recap") return <Pill label="Catch me up" onPress={() => r.open("recap")} close="Not now" onClose={() => r.dismissRecap()} />;
  return null;
}
