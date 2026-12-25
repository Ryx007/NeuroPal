"use client";
// Places, bookmarks and highlights from a time without a connection, of
// documents that aren't open now (the open one looks after itself): sent when
// the app starts and whenever the server can be reached again.
import { useEffect } from "react";
import { connectionStore } from "../connection";
import { saveProgress } from "../documents";
import { saveMarks, savePlace, unsent } from "../offline";
import { mergeAnnotations } from "./core";
import { exchange } from "./marks";

/** Documents open in a reader in this tab. */
export const openDocuments = new Set<string>();

let sending = false;

async function send() {
  if (sending) return;
  sending = true;
  try {
    const { places, marks } = await unsent();
    for (const p of places) {
      if (openDocuments.has(p.id)) continue;
      // `at` says when: a newer place from another device stays.
      if (p.body) await saveProgress(p.id, { ...p.body, at: p.at });
      await savePlace({ ...p, unsent: false });
    }
    for (const m of marks) {
      if (openDocuments.has(m.id)) continue;
      const { answer } = await exchange(m.id, m.items, new Set(m.dirty));
      await saveMarks({ id: m.id, items: mergeAnnotations(m.items, answer), dirty: [] });
    }
  } catch {
    /* still no connection: the next time */
  } finally {
    sending = false;
  }
}

export function useUnsent(on: boolean) {
  useEffect(() => {
    if (!on) return;
    const start = window.setTimeout(() => void send(), 1500);
    let was = connectionStore.get();
    const off = connectionStore.subscribe(() => {
      const now = connectionStore.get();
      const back = now.online && now.server === "ok" && !(was.online && was.server === "ok");
      was = now;
      if (back) void send();
    });
    return () => {
      window.clearTimeout(start);
      off();
    };
  }, [on]);
}
