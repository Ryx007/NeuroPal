// What the library and the reader say about a document: one way to say each thing.
import { durationText } from "../reader-core/index";

const PREPARING = ["pending", "parsing", "chunking", "embedding"];
export const isPreparing = (doc) => PREPARING.includes(doc?.status);

const TYPES = { pdf: "PDF", epub: "EPUB", docx: "Word", pptx: "Slides", md: "Markdown", txt: "Text", djvu: "DjVu", arxiv: "arXiv", web: "Web page" };
export const typeLabel = (type) => TYPES[type] || String(type || "File").toUpperCase();

export const percent = (x) => `${Math.round(Math.max(0, Math.min(1, x || 0)) * 100)} %`;

/** counted(1, "page") → "1 page", counted(2000, "page") → "2,000 pages" */
export const counted = (n, one) => `${n.toLocaleString("en")} ${one}${n === 1 ? "" : "s"}`;

export const authorOf = (doc) => (doc.meta?.authors || []).join(", ");

/** What the server is doing with a document. */
export function stageWords(status) {
  switch (status) {
    case "pending":
      return "Waiting to start";
    case "parsing":
      return "Reading the file";
    case "chunking":
      return "Splitting into passages";
    case "embedding":
      return "Preparing it for questions";
    default:
      return "Working on it";
  }
}

/** Why it couldn't be prepared, said plainly; `detail` keeps the server's own words. */
export function failureWords(doc) {
  const raw = String(doc.ingestError || "").trim();
  const stage = (doc.ingestStage || /^failed at (\w+)/i.exec(raw)?.[1] || "").toLowerCase();
  // Already plain words (no stage in front, no codes, paths or numbers)?
  const plain = raw && raw.length < 140 && !stage && !/[:/\\{}<>]|\b[A-Z_]{4,}\b|\d{3,}/.test(raw);
  let summary = "Preparing it didn’t finish.";
  if (/no text found|no extractable text/i.test(raw)) summary = "No readable text was found in this file. If it is a scan, a copy with a text layer works better.";
  else if (/password|encrypt/i.test(raw)) summary = "This file is locked with a password, so it can’t be read.";
  else if (/too large|too big|budget|entries/i.test(raw)) summary = "This file is larger than the server can take.";
  else if (stage === "parsing" || stage === "extracting") summary = "The text in this file couldn’t be read.";
  else if (stage === "chunking") summary = "The file was read, but splitting it into passages didn’t finish.";
  else if (stage === "embedding") summary = "The text was read, but preparing it for questions didn’t finish. Trying again goes on where it stopped.";
  else if (plain) summary = raw;
  return { summary, detail: raw && !plain && raw !== summary ? raw : null };
}

/** { author, preparing, failed, finished, read 0…1, line: "35 min left" } */
export function docFacts(doc, wpm) {
  const preparing = isPreparing(doc);
  const failed = doc.status === "failed" ? failureWords(doc).summary : null;
  const read = Math.min(1, Math.max(0, doc.readingProgress || 0));
  const finished = read >= 0.995;
  const left = doc.wordCount ? durationText(doc.wordCount * (1 - read), wpm) : "";
  const line = preparing
    ? `Preparing ${percent(doc.progress)}`
    : failed
      ? "Not ready"
      : finished
        ? "Finished"
        : read > 0
          ? left
            ? `${left} left`
            : `${percent(read)} read`
          : left || "Not started";
  return { author: authorOf(doc), preparing, failed, finished, read, line };
}

/** "3 days ago" */
export function ago(iso, now = Date.now()) {
  const t = Date.parse(iso || "");
  if (!Number.isFinite(t)) return null;
  const s = Math.max(0, (now - t) / 1000);
  if (s < 90) return "just now";
  if (s < 3600) return `${Math.round(s / 60)} min ago`;
  if (s < 86400) return `${Math.round(s / 3600)} h ago`;
  const d = Math.round(s / 86400);
  if (d === 1) return "yesterday";
  if (d < 14) return `${d} days ago`;
  return dayText(iso);
}

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
/** "24 December 2026" */
export function dayText(iso) {
  const d = new Date(iso || NaN);
  return Number.isFinite(d.getTime()) ? `${d.getDate()} ${MONTHS[d.getMonth()]} ${d.getFullYear()}` : "";
}

const NAMES = { en: "English", it: "Italian", de: "German", fr: "French", es: "Spanish", pt: "Portuguese", nl: "Dutch", hi: "Hindi", bn: "Bengali", ta: "Tamil", ja: "Japanese", ko: "Korean", zh: "Chinese", ru: "Russian", el: "Greek", ar: "Arabic", he: "Hebrew" };
export const languageName = (lang) => NAMES[lang] || lang;
