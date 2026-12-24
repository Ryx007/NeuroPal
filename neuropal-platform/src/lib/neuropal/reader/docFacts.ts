// What the library, Home and "About this document" say about a document: one
// way to say each thing.
import { docId, PROCESSING, type DocumentStatus, type NPDocument } from "../types";
import { durationText } from "./core";
import { failureWords, percent } from "./format";

export interface DocFacts {
  id: string;
  title: string;
  author: string;
  preparing: boolean;
  failed: string | null;
  finished: boolean;
  /** 0…1 */
  read: number;
  /** "35 min left", "Preparing 62 %", "Finished", "2 h 10 min" */
  line: string;
}

export function docFacts(d: NPDocument, wpm: number): DocFacts {
  const preparing = PROCESSING.includes(d.status as DocumentStatus);
  const failed = d.status === "failed" ? failureWords(d).summary : null;
  const read = Math.min(1, Math.max(0, d.readingProgress ?? 0));
  const finished = read >= 0.995;
  const words = d.wordCount ?? 0;
  const left = words ? durationText(words * (1 - read), wpm) : "";
  const line = preparing
    ? `Preparing ${percent(d.progress ?? 0)}`
    : failed
      ? "Not ready"
      : finished
        ? "Finished"
        : read > 0
          ? left
            ? `${left} left`
            : `${percent(read)} read`
          : left || "Not started";
  return { id: docId(d), title: d.title || "Untitled", author: (d.meta?.authors ?? []).join(", "), preparing, failed, finished, read, line };
}
