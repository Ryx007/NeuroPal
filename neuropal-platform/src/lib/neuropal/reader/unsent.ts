"use client";
// Places, bookmarks and highlights that the server hasn't heard of, of
// documents that aren't open now (the open one looks after itself): sent when
// the app starts, whenever the server can be reached again, and before signing
// out.
import { useEffect } from "react";
import { ApiError } from "../client";
import { connectionStore } from "../connection";
import { getProgress, saveProgress } from "../documents";
import { dropLeft, forgetDocument, saveMarks, savePlace, unsent, type SavedMarks, type SavedPlace } from "../offline";
import { mergeAnnotations, packPosition, placeFromSession, placeMayGo } from "./core";
import { exchange } from "./marks";

/** Documents open in a reader in this tab. */
export const openDocuments = new Set<string>();

async function sendPlace(p: SavedPlace) {
  if (p.body) {
    // Read on elsewhere while this device was offline: it waits until the
    // document is opened, where the person sees both places.
    if (!placeMayGo(p, placeFromSession(await getProgress(p.id), p.kind, packPosition))) return;
    await saveProgress(p.id, { ...p.body, at: p.at });
  }
  await savePlace({ ...p, unsent: false, heard: p.at });
}

async function sendMarks(m: SavedMarks) {
  const { answer } = await exchange(m.id, m.items, new Set(m.dirty));
  await saveMarks({ id: m.id, items: mergeAnnotations(m.items, answer), dirty: [] });
}

let sending: Promise<number> | null = null;

/** Send what waits. Answers how many documents still have something waiting that ought to go. */
export function sendUnsent(): Promise<number> {
  sending ??= (async () => {
    const { places, marks } = await unsent();
    const jobs = [...places.map((p) => ({ id: p.id, go: () => sendPlace(p) })), ...marks.map((m) => ({ id: m.id, go: () => sendMarks(m) }))];
    const left = new Set<string>();
    let away = false;
    for (const { id, go } of jobs) {
      if (openDocuments.has(id)) continue;
      if (away) left.add(id);
      else {
        try {
          await go();
        } catch (e) {
          // Deleted meanwhile: nobody waits for it any more. One the server
          // doesn't take doesn't hold up the others.
          if (e instanceof ApiError && e.status === 404) await forgetDocument(id);
          else left.add(id);
          away = !(e instanceof ApiError) || e.offline || e.status === 401;
        }
      }
    }
    if (jobs.length && !left.size) dropLeft();
    return left.size;
  })().finally(() => {
    sending = null;
  });
  return sending;
}

export function useUnsent(on: boolean) {
  useEffect(() => {
    if (!on) return;
    const start = window.setTimeout(() => void sendUnsent(), 1500);
    let was = connectionStore.get();
    const off = connectionStore.subscribe(() => {
      const now = connectionStore.get();
      const back = now.online && now.server === "ok" && !(was.online && was.server === "ok");
      was = now;
      if (back) void sendUnsent();
    });
    return () => {
      window.clearTimeout(start);
      off();
    };
  }, [on]);
}
