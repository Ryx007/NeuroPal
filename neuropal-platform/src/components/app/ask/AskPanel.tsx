"use client";
// Ask: a conversation with the open document. Answers come from it and say
// where (a source goes to the passage and flashes it). What the server
// writes is untrusted text: rendered through the safe Markdown renderer.
import { useCallback, useEffect, useId, useLayoutEffect, useRef, type FormEvent, type KeyboardEvent } from "react";
import { CalmLine } from "@/components/app/common/HelpLines";
import { CloseIcon, RefreshIcon, SendIcon } from "@/components/app/common/icons";
import { citeLabel } from "@/lib/neuropal/reader/format";
import { Markdown } from "@/lib/neuropal/reader/markdown";
import type { Citation } from "@/lib/neuropal/types";
import { CopyButton, Sources } from "../reader/study/parts";
import styles from "../reader/study/study.module.css";
import { useReader, useUnavailable } from "../reader/useReader";
import { askAgain, dropQuote, loadHistory, sendQuestion, setDraft, useAsk, type AskMessage } from "./state";

const STARTERS = ["Explain this in plain language", "Why does this matter?", "Give a concrete example", "What should I remember for an exam?"];

export function AskPanel({ onGo }: { onGo: () => void }) {
  const r = useReader();
  const docId = r.id;
  const id = useId();
  const { messages, history, historyError, waiting, draft, quote } = useAsk(docId);
  const unavailable = useUnavailable("Ask");
  const scroll = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    if (!unavailable) loadHistory(docId);
  }, [docId, unavailable]);

  // The newest at the bottom, in view.
  useEffect(() => {
    scroll.current?.scrollTo({ top: scroll.current.scrollHeight });
  }, [messages.length, waiting]);

  // The field grows with what is written, up to seven lines.
  useLayoutEffect(() => {
    const el = input.current;
    if (!el) return;
    el.style.height = "auto";
    el.style.height = `${Math.min(176, el.scrollHeight + 2)}px`;
  }, [draft]);

  const cite = useCallback(
    async (c: Citation) => {
      const found = await r.cite(c);
      if (found) onGo();
      return found;
    },
    [r, onGo],
  );

  const send = (text: string) => {
    if (!unavailable) void sendQuestion(docId, text);
  };
  const onSubmit = (e: FormEvent) => {
    e.preventDefault();
    send(draft);
  };
  const onKeyDown = (e: KeyboardEvent<HTMLTextAreaElement>) => {
    if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
      e.preventDefault();
      send(draft);
    }
  };

  return (
    <div className={styles.tool}>
      <div ref={scroll} className={styles.scroll} tabIndex={-1}>
        {unavailable ? <p>{unavailable}</p> : null}
        {!messages.length && !unavailable ? (
          <>
            <p>Answers come from this document and say where they were found.</p>
            <ul className={styles.starters} aria-label="Questions to start with">
              {STARTERS.map((s) => (
                <li key={s}>
                  <button type="button" className="np-chip" onClick={() => send(s)}>
                    {s}
                  </button>
                </li>
              ))}
            </ul>
            {history === "loading" ? <p className="np-muted">Loading earlier questions…</p> : null}
          </>
        ) : null}
        {history === "error" ? (
          <div className={styles.problem}>
            <p>Earlier questions couldn’t be loaded. {historyError}</p>
            <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={() => loadHistory(docId, true)}>
              <RefreshIcon />
              Try again
            </button>
          </div>
        ) : null}
        {messages.length ? (
          <ol className={styles.thread}>
            {messages.map((m) => (m.role === "user" ? <Question key={m.id} m={m} waiting={waiting} onAgain={() => void askAgain(docId, m)} /> : <Answer key={m.id} m={m} onCite={cite} />))}
            {waiting ? (
              <li className={styles.waiting} role="status">
                Reading the document…
              </li>
            ) : null}
          </ol>
        ) : null}
      </div>

      <form className={styles.form} onSubmit={onSubmit}>
        {quote ? (
          <p className={styles.quoted}>
            <span>“{quote}”</span>
            <button type="button" className="np-icon-btn" aria-label="Ask without these words" onClick={() => dropQuote(docId)}>
              <CloseIcon />
            </button>
          </p>
        ) : null}
        <div className={styles.inputRow}>
          <label htmlFor={`${id}-q`} className="np-sr-only">
            Your question
          </label>
          <textarea
            ref={input}
            id={`${id}-q`}
            className="np-input"
            rows={1}
            value={draft}
            placeholder={quote ? "What about these words?" : "Your question"}
            disabled={!!unavailable}
            onChange={(e) => setDraft(docId, e.target.value)}
            onKeyDown={onKeyDown}
            data-autofocus
          />
          <button type="submit" className={`np-btn ${styles.send}`} aria-label="Ask" title="Ask (Enter)" disabled={!draft.trim() || waiting || !!unavailable}>
            <SendIcon />
          </button>
        </div>
      </form>
    </div>
  );
}

function Question({ m, waiting, onAgain }: { m: AskMessage; waiting: boolean; onAgain: () => void }) {
  return (
    <li className={styles.question}>
      <span className="np-sr-only">You asked: </span>
      <span className={styles.asked}>{m.content}</span>
      {m.error ? (
        <span className={styles.problem}>
          <span>Not answered. {m.error}</span>
          <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={onAgain} disabled={waiting}>
            <RefreshIcon />
            Try again
          </button>
        </span>
      ) : null}
    </li>
  );
}

function Answer({ m, onCite }: { m: AskMessage; onCite: (c: Citation) => Promise<boolean> }) {
  if (m.crisis) {
    return (
      <li className={styles.answer}>
        <p>{m.content}</p>
        <CalmLine />
      </li>
    );
  }
  return (
    <li className={styles.answer}>
      <span className="np-sr-only">Answer: </span>
      <Markdown
        text={m.content}
        className={styles.md}
        mathClassName={styles.mathInline}
        citeClassName={styles.cite}
        citationCount={m.citations.length}
        citationLabel={(n) => citeLabel(m.citations[n - 1], n)}
        onCitation={(n) => {
          const c = m.citations[n - 1];
          if (c) void onCite(c);
        }}
      />
      <Sources citations={m.citations} onCite={onCite} />
      <CopyButton text={m.content} what="Answer" />
    </li>
  );
}
