// Study material the server writes from a document: a summary, a quiz, a cheat
// sheet, flashcards. It belongs to its document: a request goes on when the
// panel or the reader closes, and what comes back lands where it was asked for
// (EXA-12). Kept while the app runs; flashcards are kept for good (the store).
import { useSyncExternalStore } from "react";

import Toast from "../components/toast";
import { announce } from "../services/announce";
import { requestFlashcards, requestStudyMaterial } from "../services/network";
import { appStore } from "../store";
import { setDeck } from "../store/slices/flashcardsSlice";
import { openNow } from "./session";

const EMPTY = { tool: "summary", options: { depth: "intuitive", questions: 10, difficulty: "mixed", cards: 15 }, summary: {}, quiz: {}, cheatsheet: {}, flashcards: {} };
const NAMES = { summary: "summary", quiz: "quiz", cheatsheet: "cheat sheet", flashcards: "flashcards" };

const documents = new Map();
const listeners = new Set();
/** What was made from a document. */
export const studyOf = (id) => documents.get(id) ?? EMPTY;
function set(id, patch) {
  documents.set(id, { ...studyOf(id), ...patch });
  listeners.forEach((fn) => fn());
}
const subscribe = (fn) => {
  listeners.add(fn);
  return () => listeners.delete(fn);
};
export const useStudy = (id) => {
  const now = () => studyOf(id);
  return useSyncExternalStore(subscribe, now, now);
};

export const chooseTool = (id, tool) => set(id, { tool });
export const chooseOption = (id, option) => set(id, { options: { ...studyOf(id).options, ...option } });
/** Which answers of the quiz are shown. */
export const reveal = (id, shown) => set(id, { quiz: { ...studyOf(id).quiz, shown } });

const stops = new Map();
export const stopMaking = (id, tool) => stops.get(`${id} ${tool}`)?.abort();

/** One tool's slot: { busy, error, result: { text, sources }, shown }. The earlier result stays until the new one is there. */
export async function make(id, tool, title) {
  if (studyOf(id)[tool].busy) return;
  const { depth, questions, difficulty, cards } = studyOf(id).options;
  const stop = new AbortController();
  stops.set(`${id} ${tool}`, stop);
  set(id, { [tool]: { ...studyOf(id)[tool], busy: true, error: null } });
  try {
    if (tool === "flashcards") {
      const deck = await requestFlashcards(id, cards, stop.signal);
      appStore.dispatch(setDeck({ docId: id, cards: deck }));
      set(id, { flashcards: {} });
    } else {
      const kind = tool === "summary" ? "summarize" : tool;
      const options = { summary: { depth }, quiz: { count: questions, difficulty }, cheatsheet: {} }[tool];
      const { answer, citations } = await requestStudyMaterial(id, kind, options, stop.signal);
      set(id, { [tool]: { result: { text: answer, sources: citations } } });
    }
    const ready = `Your ${NAMES[tool]} ${tool === "flashcards" ? "are" : "is"} ready`;
    const now = openNow();
    if (now?.id === id && now.seen && now.state.panel === "study") announce(`${ready}.`); // it is on the screen
    else Toast.show({ type: "success", text1: ready, text2: title });
  } catch (error) {
    set(id, { [tool]: { ...studyOf(id)[tool], busy: false, error: error.cancelled ? null : error.message } });
  } finally {
    stops.delete(`${id} ${tool}`);
  }
}

/** After a sign-out: nothing of the last account stays. */
export function forgetStudy() {
  for (const stop of stops.values()) stop.abort();
  documents.clear();
  listeners.forEach((fn) => fn());
}

/**
 * A quiz as the server writes it → its questions, or null when it can't be told
 * apart: numbered questions, each with a line "**Answer:** …".
 */
export function quizFrom(text) {
  const items = [];
  for (const block of String(text).split(/\n(?=\s*(?:#+\s*)?(?:\*\*)?\d{1,2}[.)]\s)/)) {
    const m = /^([\s\S]*?)\n?\s*(?:[-*]\s+)?\*{0,2}Answer\*{0,2}\s*:?\s*\*{0,2}\s*([\s\S]+)$/i.exec(block);
    if (!m || !/^\s*(?:#+\s*)?(?:\*\*)?\d{1,2}[.)]\s/.test(block)) continue;
    items.push({ question: m[1].trim(), answer: m[2].trim() });
  }
  return items.length >= 2 ? items : null;
}
