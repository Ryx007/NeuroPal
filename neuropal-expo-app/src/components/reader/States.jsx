import { useEffect, useState } from "react";
import { ScrollView, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { announce } from "../../services/announce";
import { isPreparing, percent, stageWords } from "../../reader/words";
import { DocCover } from "../library/DocCover";
import { Button, T, withAlpha } from "../primitives";
import { usePageColours, useReader, useReading } from "./useReader";

// What the page area shows when there is no page: opening, being prepared, a
// problem; and the quiet last page of a finished document.

/** Grey lines after a moment, a word after two seconds, a way out after ten. */
export function Opening({ onBack }) {
  const { ink, dim } = usePageColours();
  const [stage, setStage] = useState(0);
  useEffect(() => {
    const timers = [140, 2000, 10000].map((ms, i) => setTimeout(() => setStage(i + 1), ms));
    return () => timers.forEach(clearTimeout);
  }, []);
  useEffect(() => {
    if (stage === 2) announce("Opening…");
  }, [stage]);
  if (!stage) return null;
  return (
    <Middle>
      <View aria-hidden importantForAccessibility="no-hide-descendants" style={{ alignSelf: "stretch", gap: 18 }}>
        {[1, 0.97, 1, 0.94, 0.52, 1, 0.96, 0.7].map((w, i) => (
          <View key={i} style={{ width: `${w * 100}%`, height: 11, borderRadius: 6, backgroundColor: withAlpha(dim, 0.2) }} />
        ))}
      </View>
      {stage > 1 ? <T style={{ color: ink }}>Opening…</T> : null}
      {stage > 2 ? <Button kind="quiet" label="Back" onPress={onBack} /> : null}
    </Middle>
  );
}

export function Preparing({ onBack }) {
  const r = useReader();
  const { ink, dim } = usePageColours();
  const doc = useReading((s) => s.doc);
  if (!doc) return null;
  return (
    <Middle>
      <DocCover doc={doc} width={120} />
      <T as="section" style={{ color: ink }}>
        {doc.title}
      </T>
      <T accessibilityLiveRegion="polite" style={{ color: ink }}>{`Preparing: ${percent(doc.progress)}`}</T>
      <T as="note" style={{ color: dim }}>{`${stageWords(doc.status)}. It opens by itself as soon as there is text.`}</T>
      <Buttons>
        {r.originals ? <Button kind="quiet" label="Look at the original pages" onPress={() => r.showOriginal(1)} /> : null}
        <Button kind="quiet" label="Back" onPress={onBack} />
      </Buttons>
    </Middle>
  );
}

export function Problem({ onBack }) {
  const r = useReader();
  const { ink, dim } = usePageColours();
  const problem = useReading((s) => s.problem);
  const doc = useReading((s) => s.doc);
  const [detail, setDetail] = useState(false);
  if (!problem) return null;
  const failed = problem.kind === "failed";
  return (
    <Middle>
      {doc ? <DocCover doc={doc} width={96} /> : null}
      <T as="section" accessibilityRole="alert" style={{ color: ink }}>
        {problem.text}
      </T>
      {problem.detail ? (
        detail ? (
          <T as="note" selectable style={{ color: dim }}>
            {problem.detail}
          </T>
        ) : (
          <Button kind="plain" label="What the server said" onPress={() => setDetail(true)} />
        )
      ) : null}
      <Buttons>
        {failed ? <Button icon="refresh" label="Process again" onPress={() => r.processAgain()} /> : problem.kind !== "missing" ? <Button icon="refresh" label="Try again" onPress={() => r.retry()} /> : null}
        {failed && r.originals ? <Button kind="quiet" label="Look at the original pages" onPress={() => r.showOriginal(1)} /> : null}
        <Button kind="quiet" label="Back" onPress={onBack} />
      </Buttons>
    </Middle>
  );
}

export function EndPage({ onBack }) {
  const r = useReader();
  const { ink } = usePageColours();
  const title = useReading((s) => s.doc?.title ?? "");
  return (
    <Middle>
      <T as="section" style={{ color: ink }}>{`You finished “${title}”.`}</T>
      <Buttons>
        <Button label="Back to the library" onPress={onBack} />
        <Button kind="quiet" label="Study" onPress={() => r.open("study")} />
        <Button kind="quiet" label="Read again" onPress={() => r.readAgain()} />
      </Buttons>
    </Middle>
  );
}

/** The document is read while the server still works on it. */
export function PreparingLine() {
  const { page, dim } = usePageColours();
  const insets = useSafeAreaInsets();
  const doc = useReading((s) => (s.phase === "open" && isPreparing(s.doc) ? s.doc : null));
  if (!doc) return null;
  return (
    <View pointerEvents="none" style={{ position: "absolute", top: insets.top + 2, alignSelf: "center", paddingHorizontal: 10, borderRadius: 10, backgroundColor: page }}>
      <T as="note" style={{ fontSize: 13, lineHeight: 18, color: dim }}>{`Preparing: ${percent(doc.progress)}`}</T>
    </View>
  );
}

const Buttons = ({ children }) => <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 8 }}>{children}</View>;

function Middle({ children }) {
  const { page } = usePageColours();
  const insets = useSafeAreaInsets();
  return (
    <ScrollView
      style={{ position: "absolute", top: 0, left: 0, right: 0, bottom: 0, backgroundColor: page }}
      contentContainerStyle={{ flexGrow: 1, justifyContent: "center", alignItems: "flex-start", gap: 16, paddingHorizontal: 28, paddingTop: insets.top + 72, paddingBottom: insets.bottom + 72, width: "100%", maxWidth: 520, alignSelf: "center" }}
    >
      {children}
    </ScrollView>
  );
}
