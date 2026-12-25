"use client";
// Study: make study material from the open document: a summary, a quiz, a
// cheat sheet, flashcards, or an explanation of a passage. What the server
// writes is untrusted text: rendered through the safe Markdown renderer.
// Results stay per document when the panel closes (state.ts), and a request
// keeps going meanwhile.
import { useCallback, useEffect, useState } from "react";
import { announce } from "@/components/app/common/announce";
import { ChoiceChips } from "@/components/app/common/bits";
import { Tabs } from "@/components/app/common/Tabs";
import { CalmLine } from "@/components/app/common/HelpLines";
import { citeLabel } from "@/lib/neuropal/reader/format";
import { Markdown } from "@/lib/neuropal/reader/markdown";
import { PASSAGE_MAX, QUIZ_COUNTS } from "@/lib/neuropal/study";
import type { Citation, QuizDifficulty, StudyDepth } from "@/lib/neuropal/types";
import { useReader, useReading, useUnavailable } from "../useReader";
import { FlashcardsView } from "./FlashcardsView";
import { CopyButton, Failure, Made, Sources, Working } from "./parts";
import { QuizView } from "./QuizView";
import {
  cancel,
  DEPTH_LABELS,
  DIFFICULTY_LABELS,
  explainNow,
  markViewing,
  run,
  selectTool,
  setOptions,
  setRevealed,
  TOOLS,
  useStudy,
  type DocStudy,
  type StudyTool,
} from "./state";
import styles from "./study.module.css";

const DEPTHS = (["quick", "intuitive", "comprehensive"] as StudyDepth[]).map((d) => ({ value: d, label: DEPTH_LABELS[d] }));
const DIFFICULTIES = (["mixed", "easy", "hard"] as QuizDifficulty[]).map((d) => ({ value: d, label: DIFFICULTY_LABELS[d] }));
const QUIZ_CHOICES = QUIZ_COUNTS.map((n) => ({ value: n as number, label: String(n), ariaLabel: `${n} questions` }));

const INTRO: Record<Exclude<StudyTool, "flashcards" | "explain">, string> = {
  summary: "Quick gives the main points, intuitive explains in plain words, comprehensive goes section by section.",
  quiz: "Each answer stays hidden until you ask for it.",
  cheatsheet: "One page: the definitions, the results, the pitfalls, and the argument in short.",
};

const FIRST_LABEL: Record<Exclude<StudyTool, "flashcards">, string> = {
  summary: "Make a summary",
  quiz: "Make a quiz",
  cheatsheet: "Make a cheat sheet",
  explain: "Explain",
};

const WORKING: Record<Exclude<StudyTool, "flashcards">, string> = {
  summary: "Reading the document and writing your summary…",
  quiz: "Reading the document and writing your quiz…",
  cheatsheet: "Reading the document and writing your cheat sheet…",
  explain: "Reading around the passage and writing an explanation…",
};

export function StudyPanel({ onGo }: { onGo: () => void }) {
  const r = useReader();
  const docId = r.id;
  const docTitle = useReading((s) => s.doc?.title ?? "");
  const study = useStudy(docId);
  const { tool } = study;
  const unavailable = useUnavailable("Study");
  useEffect(() => markViewing(docId), [docId]);

  const cite = useCallback(
    async (c: Citation) => {
      const found = await r.cite(c);
      if (found) onGo();
      return found;
    },
    [r, onGo],
  );

  return (
    <div className={styles.tool}>
      <Tabs
        label="Study tools"
        tabs={TOOLS.map((t) => {
          const { running, error } = study.tools[t.id];
          return {
            id: t.id,
            label: (
              <>
                {t.label}
                {running ? (
                  <>
                    <span className={styles.busy} aria-hidden="true" />
                    <span className="np-sr-only">, working</span>
                  </>
                ) : error ? (
                  <span className="np-sr-only">, not made</span>
                ) : null}
              </>
            ),
          };
        })}
        value={tool}
        onChange={(t) => selectTool(docId, t)}
        className={styles.scroll}
      >
        {unavailable ? <p>{unavailable}</p> : null}
        {tool === "flashcards" ? (
          <FlashcardsView docId={docId} docTitle={docTitle} study={study} unavailable={unavailable} />
        ) : (
          <TextTool key={tool} tool={tool} docId={docId} docTitle={docTitle} study={study} unavailable={unavailable} onCite={cite} />
        )}
      </Tabs>
    </div>
  );
}

// ---- summary, quiz, cheat sheet, explain ----------------------------------------------------

function TextTool({
  tool,
  docId,
  docTitle,
  study,
  unavailable,
  onCite,
}: {
  tool: Exclude<StudyTool, "flashcards">;
  docId: string;
  docTitle: string;
  study: DocStudy;
  unavailable: string | null;
  onCite: (c: Citation) => Promise<boolean>;
}) {
  const slot = study.tools[tool];
  const o = study.options;
  const busy = slot.running;
  const result = slot.result;
  const needsPassage = tool === "explain" && !study.passage;
  const blocked = !!unavailable || needsPassage;
  const label = busy ? "Working…" : result ? "Make a new one" : slot.error?.retry ? "Try again" : FIRST_LABEL[tool];
  const go = () => {
    if (busy || blocked) return;
    run(docId, tool, docTitle);
  };

  return (
    <>
      {tool === "explain" ? (
        <Passage docId={docId} docTitle={docTitle} passage={study.passage} blocked={!!unavailable} />
      ) : result ? null : (
        <p>{INTRO[tool]}</p>
      )}

      {tool === "summary" ? <ChoiceChips label="Depth" value={o.depth} choices={DEPTHS} onChange={(v) => setOptions(docId, { depth: v })} /> : null}
      {tool === "explain" ? <ChoiceChips label="Depth" value={o.explainDepth} choices={DEPTHS} onChange={(v) => setOptions(docId, { explainDepth: v })} /> : null}
      {tool === "quiz" ? (
        <div className={styles.optionRow}>
          <ChoiceChips label="Questions" value={o.quizCount} choices={QUIZ_CHOICES} onChange={(v) => setOptions(docId, { quizCount: v })} />
          <ChoiceChips label="Difficulty" value={o.quizDifficulty} choices={DIFFICULTIES} onChange={(v) => setOptions(docId, { quizDifficulty: v })} />
        </div>
      ) : null}

      {needsPassage ? null : (
        <div className={styles.actions}>
          <button type="button" className={result ? "np-btn np-btn--ghost" : "np-btn"} onClick={go} aria-disabled={busy || blocked ? true : undefined}>
            {label}
          </button>
          {result && !busy ? <CopyButton text={result.markdown} what={result.label} /> : null}
        </div>
      )}

      {busy ? <Working title={WORKING[tool]} startedAt={busy.startedAt} onCancel={() => cancel(docId, tool)} /> : null}
      {slot.error && !busy ? <Failure failure={slot.error} /> : null}

      {result ? (
        <div className={styles.result} data-stale={busy ? true : undefined}>
          {busy ? <p className="np-muted np-small">Your earlier one stays here until the new one is ready.</p> : null}
          {result.crisis ? <CalmLine /> : <Made label={result.label} at={result.at} />}
          {tool === "quiz" && result.quiz ? (
            <QuizView quiz={result.quiz} revealed={study.revealed} onRevealed={(next) => setRevealed(docId, next)} />
          ) : (
            <Markdown
              text={result.markdown}
              className={styles.md}
              mathClassName={styles.mathInline}
              citeClassName={styles.cite}
              citationCount={result.citations.length}
              citationLabel={(n) => citeLabel(result.citations[n - 1], n)}
              onCitation={(n) => {
                const c = result.citations[n - 1];
                if (c) void onCite(c);
              }}
            />
          )}
          <Sources citations={result.citations} onCite={onCite} />
        </div>
      ) : null}
    </>
  );
}

// ---- the passage to explain -----------------------------------------------------------------

const SHORT = 360;

function Passage({
  docId,
  docTitle,
  passage,
  blocked,
}: {
  docId: string;
  docTitle: string;
  passage: string | null;
  blocked: boolean;
}) {
  const r = useReader();
  const [full, setFull] = useState(false);
  const long = !!passage && passage.length > SHORT;
  const shown = passage && long && !full ? `${passage.slice(0, SHORT).trimEnd()}…` : passage;

  const explainSentence = () => {
    if (blocked) return;
    const s = r.sentenceHere();
    if (!s) {
      announce("There’s no sentence on this page.");
      return;
    }
    explainNow(docId, s, docTitle);
  };

  return (
    <div className={styles.passageBlock}>
      {passage ? (
        <figure className={styles.passage}>
          <figcaption className="np-label">Passage{passage.length > PASSAGE_MAX ? ` (the first ${PASSAGE_MAX.toLocaleString()} characters are explained)` : ""}</figcaption>
          <blockquote className={styles.quote}>{shown}</blockquote>
          {long ? (
            <button type="button" className="np-btn np-btn--quiet np-btn--small" aria-expanded={full} onClick={() => setFull((v) => !v)}>
              {full ? "Show less" : "Show the whole passage"}
            </button>
          ) : null}
        </figure>
      ) : (
        <p>Select some words on the page, then More, Explain this. Or start with the sentence you are at.</p>
      )}
      <div className={styles.actions}>
        <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={explainSentence} aria-disabled={blocked || undefined}>
          Explain the sentence I’m at
        </button>
      </div>
    </div>
  );
}
