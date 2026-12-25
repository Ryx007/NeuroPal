"use client";
// Ask's conversation for this tab, per document. It lives outside the panel:
// closing Ask to read on, or turning a tablet, keeps the draft and lets a
// question on its way arrive. It is the account's, so it goes (requests
// stopped) when the session ends.
import { useCallback, useSyncExternalStore } from "react";
import { announce } from "@/components/app/common/announce";
import { CRISIS_REPLY, looksLikeOwnCrisis } from "@/lib/neuropal/crisis";
import { ask, chatHistory } from "@/lib/neuropal/documents";
import { onForget } from "@/lib/neuropal/localData";
import { askErrorText } from "@/lib/neuropal/reader/format";
import { markdownToPlain } from "@/lib/neuropal/reader/markdown";
import type { Citation } from "@/lib/neuropal/types";

export interface AskMessage {
  id: string;
  role: "user" | "assistant";
  content: string;
  citations: Citation[];
  /** A question that wasn't answered, and why. */
  error?: string;
  /** Not an answer about the document: people to call come with it. */
  crisis?: boolean;
}

export interface AskState {
  messages: AskMessage[];
  history: "none" | "loading" | "ok" | "error";
  historyError: string | null;
  waiting: boolean;
  draft: string;
  /** Words from the page the question is about. */
  quote: string | null;
}

const EMPTY: AskState = { messages: [], history: "none", historyError: null, waiting: false, draft: "", quote: null };
const QUOTE_MAX = 1200;
const QUESTION_MAX = 2000;

const docs = new Map<string, AskState>();
const running = new Map<string, AbortController>();
const listeners = new Set<() => void>();
let seq = 0;

const get = (id: string) => docs.get(id) ?? EMPTY;
function set(id: string, patch: Partial<AskState>) {
  docs.set(id, { ...get(id), ...patch });
  listeners.forEach((l) => l());
}
const subscribe = (l: () => void) => {
  listeners.add(l);
  return () => {
    listeners.delete(l);
  };
};

export function useAsk(id: string): AskState {
  const read = useCallback(() => get(id), [id]);
  return useSyncExternalStore(subscribe, read, () => EMPTY);
}

export const setDraft = (id: string, draft: string) => set(id, { draft: draft.slice(0, QUESTION_MAX) });
export const dropQuote = (id: string) => set(id, { quote: null });

/** "Ask" on selected words: the next question is about them. */
export function quoteForAsk(id: string, text: string) {
  const t = text.replace(/\s+/g, " ").trim();
  set(id, { quote: t.length > QUOTE_MAX ? `${t.slice(0, QUOTE_MAX)}…` : t || null });
}

/** Earlier questions, once per tab. */
export function loadHistory(id: string, again = false) {
  const { history } = get(id);
  if (history === "loading" || (history !== "none" && !again)) return;
  set(id, { history: "loading", historyError: null });
  const before = docs;
  chatHistory(id).then(
    (rows) => {
      if (docs !== before || !docs.has(id)) return;
      const earlier: AskMessage[] = (Array.isArray(rows) ? rows : [])
        .filter((m) => m && (m.role === "user" || m.role === "assistant") && typeof m.content === "string")
        .map((m, i) => ({ id: String(m._id ?? m.id ?? `h${i}`), role: m.role as "user" | "assistant", content: m.content, citations: Array.isArray(m.citations) ? m.citations : [] }));
      set(id, { messages: [...earlier, ...get(id).messages], history: "ok" });
    },
    (e: unknown) => {
      if (docs.has(id)) set(id, { history: "error", historyError: askErrorText(e) });
    },
  );
}

export async function sendQuestion(id: string, text: string) {
  const { waiting, quote } = get(id);
  const question = text.trim().slice(0, QUESTION_MAX);
  if (!question || waiting) return;
  const asked: AskMessage = { id: `local-${++seq}`, role: "user", content: quote ? `${question}\n\n“${quote}”` : question, citations: [] };
  set(id, { messages: [...get(id).messages, asked], draft: "", quote: null });
  await answer(id, asked);
}

/** Ask one of the unanswered questions again. */
export async function askAgain(id: string, message: AskMessage) {
  if (get(id).waiting) return;
  const asked = { ...message, error: undefined };
  set(id, { messages: [...get(id).messages.filter((m) => m.id !== message.id), asked] });
  await answer(id, asked);
}

async function answer(id: string, asked: AskMessage) {
  const reply = (m: Omit<AskMessage, "id" | "role">) => set(id, { waiting: false, messages: [...get(id).messages, { id: `local-${++seq}`, role: "assistant", ...m }] });
  // About the person, not about the document: it never leaves this device.
  if (looksLikeOwnCrisis(asked.content)) {
    reply({ content: CRISIS_REPLY, citations: [], crisis: true });
    announce(CRISIS_REPLY, { assertive: true });
    return;
  }
  const ctrl = new AbortController();
  running.set(id, ctrl);
  set(id, { waiting: true });
  try {
    const r = await ask(id, asked.content, undefined, ctrl.signal);
    if (ctrl.signal.aborted) return;
    const content = typeof r?.answer === "string" && r.answer.trim() ? r.answer : "No answer came back. Try asking it another way.";
    reply({ content, citations: Array.isArray(r?.citations) ? r.citations : [], crisis: r?.crisis === true });
    const plain = markdownToPlain(content);
    announce(`Answer ready. ${plain.slice(0, 220)}${plain.length > 220 ? "…" : ""}`);
  } catch (e) {
    if (ctrl.signal.aborted) return;
    const error = askErrorText(e);
    set(id, { waiting: false, messages: get(id).messages.map((m) => (m.id === asked.id ? { ...m, error } : m)) });
    announce(`Not answered. ${error}`);
  } finally {
    if (running.get(id) === ctrl) running.delete(id);
  }
}

onForget(() => {
  running.forEach((c) => c.abort());
  running.clear();
  docs.clear();
  listeners.forEach((l) => l());
});
