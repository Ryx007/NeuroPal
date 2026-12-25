import { useEffect, useRef, useState } from "react";
import { ActivityIndicator, Pressable, ScrollView, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { forgetAnswers } from "../../store/slices/readerSlice";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { CrisisAnswer } from "../calm/HelpLines";
import { MarkdownBlocks } from "../notes/markdownPreview";
import { Button, Field, IconButton, T, withAlpha } from "../primitives";
import { useReader, useReading, useUnavailable } from "./useReader";

// Questions about this document, answered from its own text with the passages
// they come from. They belong to the document (EXA-12) and stay on this phone.

const STARTERS = ["What is this about, in plain words?", "Why does it matter?", "Give me a concrete example"];

export function AskPanel({ onGo }) {
  const r = useReader();
  const palette = usePalette();
  const dispatch = useDispatch();
  const { motionLevel } = useTheme();
  const all = useSelector((s) => s.reader.messages);
  const messages = all.filter((m) => m.documentId === r.id);
  const asking = useReading((s) => s.asking);
  const quote = useReading((s) => s.quote);
  const error = useReading((s) => s.askError);
  const unavailable = useUnavailable("Asking");
  const [text, setText] = useState("");
  const list = useRef(null);
  const last = useRef(0);

  // The newest question at the top, so its answer is read from its start.
  const count = messages.length + (asking ? 1 : 0);
  useEffect(() => {
    const t = setTimeout(() => list.current?.scrollTo({ y: Math.max(0, last.current - 8), animated: motionLevel !== "Still" }), 60);
    return () => clearTimeout(t);
  }, [count, motionLevel]);

  const ask = (question, options) => {
    const q = question.trim();
    if (!q || asking || unavailable) return;
    r.ask(q, options);
    setText("");
  };
  const cite = async (source) => {
    if (await r.cite(source)) onGo();
  };

  return (
    <View style={{ flexShrink: 1, flexGrow: 1 }}>
      <ScrollView ref={list} keyboardShouldPersistTaps="handled" style={{ flexShrink: 1, flexGrow: 1 }} contentContainerStyle={{ paddingHorizontal: 20, paddingBottom: 12, gap: 20 }}>
        {unavailable ? <T>{unavailable}</T> : null}
        {!count && !quote && !unavailable ? (
          <View style={{ gap: 8, alignItems: "flex-start" }}>
            <T tone="dim">Answers come from this document and name the page.</T>
            {STARTERS.map((s) => (
              <Button key={s} kind="quiet" label={s} onPress={() => ask(s)} />
            ))}
          </View>
        ) : null}
        {messages.map((m, i) => (
          <View key={m.id} onLayout={i === messages.length - 1 && !asking ? (e) => (last.current = e.nativeEvent.layout.y) : undefined} style={{ gap: 8 }}>
            <Asked>{m.question}</Asked>
            {m.crisis ? <CrisisAnswer reply={m.answer} /> : <MarkdownBlocks markdown={m.answer} palette={palette} fontSize={16} />}
            <Sources sources={m.sources} onCite={cite} />
          </View>
        ))}
        {asking ? (
          <View onLayout={(e) => (last.current = e.nativeEvent.layout.y)} style={{ gap: 10 }}>
            <Asked>{asking}</Asked>
            <View style={{ flexDirection: "row", alignItems: "center", gap: 10 }}>
              <ActivityIndicator color={palette.onSurfaceVariant} />
              <T tone="dim">Reading the document…</T>
            </View>
          </View>
        ) : null}
        {error ? (
          <View style={{ gap: 10 }}>
            <Asked>{error.question}</Asked>
            <T accessibilityRole="alert" tone="error">
              {error.text}
            </T>
            <Button kind="quiet" icon="refresh" label="Ask again" onPress={() => ask(error.question, { explain: error.explain })} />
          </View>
        ) : null}
        {messages.length && !asking ? <Button kind="plain" label="Clear these questions" onPress={() => dispatch(forgetAnswers(r.id))} /> : null}
      </ScrollView>
      <View style={{ paddingHorizontal: 20, paddingTop: 8, paddingBottom: 12, gap: 8 }}>
        {quote ? (
          <View style={{ flexDirection: "row", alignItems: "center", paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.control }}>
            <T as="note" numberOfLines={2} style={{ flex: 1 }}>
              {quote}
            </T>
            <IconButton icon="close" size={18} label="Ask without this passage" onPress={() => r.set({ quote: "" })} />
          </View>
        ) : null}
        {quote && !asking && !unavailable ? <Button kind="quiet" label="Explain it in plain words" onPress={() => ask("Explain this passage in plain words", { explain: true })} /> : null}
        <Field
          label="Your question"
          hideLabel
          placeholder={quote ? "Ask about this passage" : "Ask about this document"}
          value={text}
          onChangeText={setText}
          onSubmitEditing={() => ask(text)}
          returnKeyType="send"
          autoFocus={Boolean(quote)}
          editable={!unavailable}
          maxLength={2000}
          trailing={<IconButton icon="send" label="Ask" disabled={!text.trim() || Boolean(asking) || Boolean(unavailable)} onPress={() => ask(text)} color={palette.accentText} />}
        />
      </View>
    </View>
  );
}

const Asked = ({ children }) => (
  <T as="strong" accessibilityRole="header">
    {children}
  </T>
);

/** Where an answer comes from: each opens its passage on the page. */
export function Sources({ sources, onCite }) {
  const palette = usePalette();
  if (!sources?.length) return null;
  // Several passages of one page and section are one place to go to.
  const seen = new Set();
  const list = sources.filter((s) => {
    const key = `${s.page} ${s.sectionHeading}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
  return (
    <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 8 }}>
      {list.map((s, i) => {
        const label = [typeof s.page === "number" ? `p. ${s.page}` : s.sectionHeading ? "" : `Source ${i + 1}`, s.sectionHeading].filter(Boolean).join(", ");
        return (
          <Pressable
            key={i}
            onPress={() => onCite(s)}
            accessibilityRole="link"
            accessibilityLabel={`Go to ${label}`}
            style={({ pressed }) => ({ minHeight: 48, maxWidth: "100%", justifyContent: "center", paddingHorizontal: 14, borderRadius: 24, borderWidth: 1, borderColor: palette.control, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.08) : "transparent" })}
          >
            <T as="note" numberOfLines={2} style={{ color: palette.onSurface }}>
              {label}
            </T>
          </Pressable>
        );
      })}
    </View>
  );
}
