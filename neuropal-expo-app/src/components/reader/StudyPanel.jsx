import { useEffect, useState } from "react";
import { ActivityIndicator, Pressable, View } from "react-native";
import { useSelector } from "react-redux";

import { copyText } from "../../reader/device";
import { chooseOption, chooseTool, make, quizFrom, reveal, stopMaking, useStudy } from "../../reader/study";
import { announce } from "../../services/announce";
import { usePalette } from "../../theme/ThemeProvider";
import { MarkdownBlocks } from "../notes/markdownPreview";
import { Button, Choices, Rows, T, withAlpha } from "../primitives";
import Toast from "../toast";
import { Sources } from "./AskPanel";
import { Tabs } from "./controls";
import { useReader, useReading, useUnavailable } from "./useReader";

// Study: a summary, a quiz, a cheat sheet or flashcards from the open document.

const TOOLS = [
  { id: "summary", label: "Summary" },
  { id: "quiz", label: "Quiz" },
  { id: "cheatsheet", label: "Cheat sheet" },
  { id: "flashcards", label: "Cards" },
];
const DEPTHS = [
  { value: "quick", label: "Main points" },
  { value: "intuitive", label: "In plain words" },
  { value: "comprehensive", label: "Section by section" },
];
const DIFFICULTIES = [
  { value: "mixed", label: "Mixed" },
  { value: "easy", label: "Easy" },
  { value: "hard", label: "Hard" },
];
const numbers = (list) => list.map((n) => ({ value: n, label: String(n) }));
const FIRST = { summary: "Make a summary", quiz: "Make a quiz", cheatsheet: "Make a cheat sheet", flashcards: "Make cards" };

export function StudyPanel({ onGo }) {
  const r = useReader();
  const palette = usePalette();
  const id = r.id;
  const title = useReading((s) => s.doc?.title ?? "");
  const study = useStudy(id);
  const deck = useSelector((s) => s.flashcards.byDoc[id]?.cards);
  const unavailable = useUnavailable("Study");
  const { tool, options } = study;
  const { busy, error, result, shown } = study[tool];
  const has = tool === "flashcards" ? Boolean(deck?.length) : Boolean(result);
  const cite = async (source) => {
    if (await r.cite(source)) onGo();
  };
  const copy = async (text) => Toast.show((await copyText(text)) ? { text1: "Copied" } : { type: "error", text1: "Copying doesn’t work here" });

  return (
    <View>
      <Tabs label="Study" tabs={TOOLS} value={tool} onChange={(t) => chooseTool(id, t)} />
      <View style={{ gap: 18 }}>
        {tool === "summary" ? <Choices label="How" value={options.depth} options={DEPTHS} onChange={(depth) => chooseOption(id, { depth })} /> : null}
        {tool === "quiz" ? (
          <>
            <Choices label="Questions" value={options.questions} options={numbers([5, 10, 15])} onChange={(questions) => chooseOption(id, { questions })} />
            <Choices label="How hard" value={options.difficulty} options={DIFFICULTIES} onChange={(difficulty) => chooseOption(id, { difficulty })} />
          </>
        ) : null}
        {tool === "flashcards" ? <Choices label="How many" value={options.cards} options={numbers([10, 15, 25])} onChange={(cards) => chooseOption(id, { cards })} /> : null}
        {unavailable ? <T>{unavailable}</T> : null}
        {busy ? (
          <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 12 }}>
            <ActivityIndicator color={palette.onSurfaceVariant} />
            <T style={{ flexShrink: 1 }}>Reading the document. This can take a minute or two; you can go on reading.</T>
            <Button kind="plain" label="Stop" onPress={() => stopMaking(id, tool)} />
          </View>
        ) : (
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
            <Button kind={has ? "quiet" : "main"} label={has ? (tool === "flashcards" ? "Make new ones" : "Make a new one") : error ? "Try again" : FIRST[tool]} disabled={Boolean(unavailable)} onPress={() => make(id, tool, title)} />
            {result ? <Button kind="plain" icon="content-copy" label="Copy" onPress={() => copy(result.text)} /> : null}
          </View>
        )}
        {error ? (
          <T accessibilityRole="alert" tone="error">
            {error}
          </T>
        ) : null}
        {tool === "flashcards" ? deck?.length ? <Cards key={deck.length + deck[0].front} cards={deck} /> : null : null}
        {result ? tool === "quiz" ? <Quiz text={result.text} shown={shown} onShown={(next) => reveal(id, next)} /> : <MarkdownBlocks markdown={result.text} palette={palette} fontSize={16} /> : null}
        {result ? <Sources sources={result.sources} onCite={cite} /> : null}
      </View>
    </View>
  );
}

/** Each answer stays hidden until it is asked for. */
function Quiz({ text, shown = [], onShown }) {
  const palette = usePalette();
  const items = quizFrom(text);
  if (!items) return <MarkdownBlocks markdown={text} palette={palette} fontSize={16} />;
  return (
    <Rows>
      {items.map((q, i) => (
        <View key={i} style={{ paddingVertical: 14, gap: 8 }}>
          <MarkdownBlocks markdown={q.question} palette={palette} fontSize={16} />
          {shown.includes(i) ? (
            <View accessibilityLiveRegion="polite" style={{ paddingLeft: 12, borderLeftWidth: 3, borderLeftColor: palette.selectedLine }}>
              <MarkdownBlocks markdown={q.answer} palette={palette} fontSize={16} />
            </View>
          ) : (
            <Button kind="plain" label="Show the answer" accessibilityLabel={`Show the answer to question ${i + 1}`} onPress={() => onShown([...shown, i])} />
          )}
        </View>
      ))}
    </Rows>
  );
}

/** A card turns when it is tapped; "Again" puts it at the end, "Got it" takes it out. */
function Cards({ cards }) {
  const palette = usePalette();
  const [left, setLeft] = useState(() => cards.map((_, i) => i));
  const [turned, setTurned] = useState(false);
  const card = cards[left[0]];
  const known = cards.length - left.length;
  useEffect(() => {
    if (turned && card) announce(card.back);
  }, [turned, card]);

  const answer = (got) => {
    setTurned(false);
    setLeft(([first, ...rest]) => (got ? rest : [...rest, first]));
  };
  if (!card) {
    return (
      <View style={{ gap: 12 }}>
        <T as="strong">{`That was all ${cards.length} of them.`}</T>
        <Button kind="quiet" label="Go through them again" onPress={() => setLeft(cards.map((_, i) => i).sort(() => Math.random() - 0.5))} />
      </View>
    );
  }
  return (
    <View style={{ gap: 12 }}>
      <T as="note">{`${known} known, ${left.length} to go`}</T>
      <Pressable
        onPress={() => setTurned(!turned)}
        accessibilityRole="button"
        accessibilityLabel={turned ? `Answer: ${card.back}` : `Question: ${card.front}`}
        accessibilityHint={turned ? "Shows the question" : "Shows the answer"}
        style={({ pressed }) => ({ minHeight: 168, justifyContent: "center", gap: 8, padding: 20, borderRadius: palette.skin === "signal" ? palette.shape.radiusMedium : 20, borderWidth: 1.5, borderColor: turned ? palette.selectedLine : palette.control, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.06) : "transparent" })}
      >
        <T as="note">{turned ? "Answer" : "Question"}</T>
        <MarkdownBlocks markdown={turned ? card.back : card.front} palette={palette} fontSize={17} />
      </Pressable>
      {turned ? (
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
          <Button kind="quiet" label="Again" accessibilityHint="Shows this card again later" onPress={() => answer(false)} />
          <Button label="Got it" onPress={() => answer(true)} />
        </View>
      ) : (
        <Button kind="quiet" label="Show the answer" onPress={() => setTurned(true)} />
      )}
    </View>
  );
}
