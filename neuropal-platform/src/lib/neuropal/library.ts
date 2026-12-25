"use client";
// The library list, once for the whole app: the Library, Home's "Continue
// reading" and the reader (which starts loading a document before the server
// has said anything about it) read the same copy. The last one is kept on
// this device, so the library opens without a connection.
import { useSyncExternalStore } from "react";
import { deleteDocument, listDocuments } from "./documents";
import { onForget } from "./localData";
import { currentAccount } from "./owner";
import { forgetDocument, saveList, savedList } from "./offline";
import { docId, PROCESSING, type DocumentStatus, type NPDocument } from "./types";

interface Library {
  docs: NPDocument[] | null;
  /** The list is this device's copy; the server hasn't answered yet. */
  saved: boolean;
  /** The last request failed. */
  error: unknown;
}

const EMPTY: Library = { docs: null, saved: false, error: null };
let state = EMPTY;
let asking: { account: string | null; answer: Promise<void> } | null = null;
let askedAt = 0;
const listeners = new Set<() => void>();

function set(patch: Partial<Library>) {
  state = { ...state, ...patch };
  listeners.forEach((l) => l());
}

export const libraryStore = {
  subscribe(l: () => void) {
    listeners.add(l);
    return () => {
      listeners.delete(l);
    };
  },
  get: () => state,
};

export const useLibrary = (): Library => useSyncExternalStore(libraryStore.subscribe, libraryStore.get, () => EMPTY);

export const isProcessing = (d: NPDocument) => PROCESSING.includes(d.status as DocumentStatus);

/** Ask the server for the list. One request at a time: a slow answer is waited for, never cancelled by the next question. */
export function refreshLibrary(): Promise<void> {
  const account = currentAccount();
  if (asking?.account === account) return asking.answer;
  const mine = { account, answer: Promise.resolve() };
  asking = mine;
  mine.answer = (async () => {
    if (!state.docs) {
      const list = await savedList();
      if (list && !state.docs && currentAccount() === account) set({ docs: list, saved: true });
    }
    try {
      const docs = await listDocuments();
      if (currentAccount() !== account) return;
      askedAt = Date.now();
      set({ docs: Array.isArray(docs) ? docs : [], saved: false, error: null });
      void saveList(state.docs ?? []);
    } catch (e) {
      if (currentAccount() === account) set({ error: e });
    }
  })().finally(() => {
    if (asking === mine) asking = null;
  });
  return mine.answer;
}

/** The list if it is younger than this, else a fresh one. */
export function ensureLibrary(maxAgeMs = 15000): Promise<void> {
  return state.docs && !state.saved && Date.now() - askedAt < maxAgeMs ? Promise.resolve() : refreshLibrary();
}

export const knownDocument = (id: string): NPDocument | null => state.docs?.find((d) => docId(d) === id) ?? null;

export function patchDocument(id: string, patch: Partial<NPDocument>) {
  if (state.docs) set({ docs: state.docs.map((d) => (docId(d) === id ? { ...d, ...patch } : d)) });
}

export function addDocument(doc: NPDocument) {
  if (state.docs && !knownDocument(docId(doc))) set({ docs: [doc, ...state.docs] });
}

/** Delete on the server, then everywhere here. */
export async function removeDocument(id: string) {
  await deleteDocument(id);
  if (state.docs) set({ docs: state.docs.filter((d) => docId(d) !== id) });
  void forgetDocument(id);
}

onForget(() => {
  state = EMPTY;
  askedAt = 0;
  listeners.forEach((l) => l());
});
