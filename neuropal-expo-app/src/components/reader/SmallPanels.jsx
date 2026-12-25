import { useEffect, useRef, useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { useMinute } from "../../hooks/useMinute";
import { durationText, wordsLeftInBook } from "../../reader-core/index";
import { savedDocument } from "../../reader/offline";
import { counted, dayText, languageName, typeLabel } from "../../reader/words";
import { setSpeakEquations, setVoice, setWpm } from "../../store/slices/uiSlice";
import { openCalm } from "../calm/calm";
import { Button, Choices, Field, Row, Rows, T, withAlpha } from "../primitives";
import { usePalette } from "../../theme/ThemeProvider";
import { VoicePicker } from "../VoicePicker";
import { Stepper } from "./controls";
import { Dot } from "./SelectionBar";
import { HIGHLIGHTS } from "../../reader-core/index";
import { placeText, usePageColours, useReader, useReading } from "./useReader";

// The small things that open around the page: More, the voice's settings, go to
// page, the note of a highlight, the recap, and what this document is.

export function MorePanel() {
  const r = useReader();
  const book = useReading((s) => s.book);
  const original = useReading((s) => s.original !== null);
  return (
    <Rows>
      {r.recapFits() ? <Row icon="history" title="Catch me up" onPress={() => r.open("recap")} /> : null}
      {book ? <Row icon="forum" title="Ask about this document" onPress={() => r.open("ask")} /> : null}
      {book ? <Row icon="school" title="Study" onPress={() => r.open("study")} /> : null}
      {r.originals ? (
        <Row
          icon={original ? "notes" : "auto-stories"}
          title={original ? "Flowing text" : "Original pages"}
          chevron={false}
          onPress={() => {
            r.close();
            if (original) r.readOriginal();
            else r.showOriginal();
          }}
        />
      ) : null}
      {book ? <Row icon="find-in-page" title="Go to page…" onPress={() => r.open("goto")} /> : null}
      <Row icon="info-outline" title="About this document" onPress={() => r.open("about")} />
      <Row
        icon="spa"
        title="Calm"
        tone="calm"
        chevron={false}
        onPress={() => {
          r.close();
          openCalm();
        }}
      />
    </Rows>
  );
}

// ---- the voice --------------------------------------------------------------------------

export function SpeedPanel() {
  const dispatch = useDispatch();
  const wpm = useSelector((s) => s.ui.wpm);
  return <Stepper label="Words a minute" value={wpm} min={80} max={600} step={5} say={(v) => `${v} words a minute`} onChange={(v) => dispatch(setWpm(v))} slider />;
}

const MINUTES = [5, 10, 15, 25];

export function SleepPanel() {
  const r = useReader();
  const now = useMinute();
  const sleep = useReading((s) => s.voice.sleep);
  const chapters = useReading((s) => s.book?.hasChapters ?? false);
  const left = sleep?.kind === "time" ? Math.max(1, Math.ceil((sleep.until - now) / 60000)) : 0;
  return (
    <View style={{ gap: 12 }}>
      <Choices
        label="Stop reading after"
        value={!sleep ? 0 : sleep.kind === "chapter" ? "chapter" : sleep.minutes}
        options={[{ value: 0, label: "Off" }, ...MINUTES.map((m) => ({ value: m, label: `${m} min`, accessibilityLabel: `${m} minutes` })), ...(chapters ? [{ value: "chapter", label: "End of chapter" }] : [])]}
        onChange={(v) => r.setSleep(!v ? null : v === "chapter" ? "chapter" : "time", Number(v) || 0)}
      />
      {left ? <T as="note">{`${left === 1 ? "Less than a minute" : `${left} minutes`} left. The voice finishes its sentence.`}</T> : null}
    </View>
  );
}

const TONES = [
  { value: "soft", label: "Higher" },
  { value: "natural", label: "As it is" },
  { value: "deep", label: "Deeper" },
];
const EQUATIONS = [
  { value: "placeholder", label: "Say “equation”" },
  { value: "aloud", label: "Read them" },
  { value: "off", label: "Skip them" },
];

export function VoicePanel() {
  const r = useReader();
  const dispatch = useDispatch();
  const { voice, speakEquations } = useSelector((s) => s.ui);
  const lang = useReading((s) => s.book?.lang ?? "en");
  // The equations of a book are drawn, without their TeX: they can be named or skipped, not read.
  const drawn = useReading((s) => s.book?.kind === "epub");
  return (
    <View style={{ gap: 24 }}>
      <View style={{ gap: 4 }}>
        <T as="note">{`This document is in ${languageName(lang)}.`}</T>
        <T as="note">Tap a word twice to hear it from there.</T>
      </View>
      <Choices label="Pitch" value={voice} options={TONES} onChange={(v) => dispatch(setVoice(v))} />
      <Choices label="Equations" value={drawn && speakEquations === "aloud" ? "placeholder" : speakEquations} options={drawn ? EQUATIONS.filter((o) => o.value !== "aloud") : EQUATIONS} onChange={(v) => dispatch(setSpeakEquations(v))} />
      <VoicePicker lang={lang} />
      <Button kind="quiet" icon="close" label="Stop reading aloud" onPress={() => r.stopVoice()} />
    </View>
  );
}

// ---- go to page ------------------------------------------------------------------------------

export function GoToPanel() {
  const r = useReader();
  const book = useReading((s) => s.book);
  const [text, setText] = useState("");
  const [wrong, setWrong] = useState(false);
  if (!book) return null;
  const range = `This document has pages ${book.pages.real ? book.pages.anchors[0].label : 1}–${book.pages.last}.`;
  const go = () => {
    if (!text.trim()) return;
    if (r.goToPage(text)) r.close();
    else setWrong(true);
  };
  return (
    <View style={{ gap: 16 }}>
      <Field
        label="Page"
        value={text}
        onChangeText={(v) => {
          setText(v);
          setWrong(false);
        }}
        onSubmitEditing={go}
        returnKeyType="go"
        autoCapitalize="none"
        autoCorrect={false}
        autoFocus
        maxLength={12}
        error={wrong ? range : null}
        helper={range}
      />
      <Button label="Go" onPress={go} />
    </View>
  );
}

// ---- the note of a highlight -----------------------------------------------------------------------

export function NotePanel() {
  const r = useReader();
  const palette = usePalette();
  // One highlight until it closes, also while the sheet slides away.
  const [{ mark, text: quote }] = useState(r.state.selection);
  const [note, setNote] = useState(() => r.state.marks.find((a) => a.id === mark)?.note ?? "");
  // Kept while typing, and at once when this closes or the app goes to the background.
  const latest = useRef(note);
  latest.current = note;
  useEffect(() => {
    const t = setTimeout(() => r.saveNote(mark, note), 800);
    return () => clearTimeout(t);
  }, [r, mark, note]);
  useEffect(() => r.typing(() => r.saveNote(mark, latest.current)), [r, mark]);
  return (
    <View style={{ gap: 16 }}>
      <T as="note" numberOfLines={4} style={{ paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.control }}>
        {quote}
      </T>
      <Field label="Your note" value={note} onChangeText={setNote} multiline autoFocus maxLength={4000} />
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
        <Button label="Done" onPress={() => r.close()} />
        <Button kind="quiet" icon="delete-outline" label="Remove highlight" onPress={() => r.remove(mark)} />
      </View>
    </View>
  );
}

// ---- catch me up ------------------------------------------------------------------------------------

export function RecapPanel({ onGo }) {
  const r = useReader();
  const palette = usePalette();
  const { dark } = usePageColours();
  const { busy, recap, local, note } = useReading((s) => s.recap);
  return (
    <View style={{ gap: 14 }}>
      {busy ? (
        <>
          <T>Reading what comes before this page…</T>
          <View aria-hidden importantForAccessibility="no-hide-descendants" style={{ gap: 14 }}>
            {[1, 0.92, 0.97, 0.6].map((w, i) => (
              <View key={i} style={{ width: `${w * 100}%`, height: 11, borderRadius: 6, backgroundColor: withAlpha(palette.outline, 0.35) }} />
            ))}
          </View>
        </>
      ) : null}
      {recap ? (
        <>
          <T as="strong">{recap.where}</T>
          {recap.points.map((p) => (
            <View key={p} style={{ flexDirection: "row", gap: 10 }}>
              <T aria-hidden>•</T>
              <T style={{ flex: 1 }}>{p}</T>
            </View>
          ))}
          {recap.terms.map((t) => (
            <View key={t.term}>
              <T as="label">{t.term}</T>
              <T>{t.meaning}</T>
            </View>
          ))}
          <T as="note">Only from what comes before this page.</T>
        </>
      ) : null}
      {note ? <T>{note}</T> : null}
      {local?.text ? <T style={{ paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.control }}>{local.text}</T> : null}
      {local?.marks.length ? (
        <View>
          <T as="label">Your latest highlights</T>
          <Rows>
            {local.marks.map((a) => (
              <Row
                key={a.id}
                left={<Dot colour={HIGHLIGHTS.find((h) => h.name === a.color)} dark={dark} />}
                title={a.excerpt}
                chevron={false}
                onPress={() => {
                  r.go(a.wordStart, { flash: [a.wordStart, a.wordEnd] });
                  onGo();
                }}
              />
            ))}
          </Rows>
        </View>
      ) : null}
    </View>
  );
}

// ---- about this document ----------------------------------------------------------------------------------

export function AboutPanel() {
  const r = useReader();
  const wpm = useSelector((s) => s.ui.wpm);
  const doc = useReading((s) => s.doc);
  const book = useReading((s) => s.book);
  const position = useReading((s) => s.position);
  const [saved, setSaved] = useState(null);
  useEffect(() => {
    let here = true;
    savedDocument(r.id).then((d) => here && setSaved(d));
    return () => {
      here = false;
    };
  }, [r]);
  if (!doc) return null;
  const words = book ? book.timeline.total : doc.wordCount || 0;
  const facts = [
    ["Title", doc.title],
    ["Author", book?.author],
    ["Kind", typeLabel(doc.type)],
    ["Language", book && languageName(book.lang)],
    ["Length", [book ? counted(book.pages.count, "page") : "", words ? counted(words, "word") : ""].filter(Boolean).join(", ")],
    ["You are on", book && placeText(book, position)],
    ["Left to read", book && durationText(wordsLeftInBook(book.timeline, position), wpm)],
    ["Added", dayText(doc.createdAt)],
    ["Without a connection", saved?.complete ? "Opens: it is saved on this device" : "Being saved on this device"],
  ];
  return (
    <Rows>
      {facts
        .filter(([, v]) => v)
        .map(([k, v]) => (
          <View key={k} accessible style={{ paddingVertical: 10 }}>
            <T as="note">{k}</T>
            <T>{v}</T>
          </View>
        ))}
    </Rows>
  );
}
