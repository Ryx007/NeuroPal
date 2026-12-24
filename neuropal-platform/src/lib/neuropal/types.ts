// The server's JSON (docs/BRAIN.md §4), as the web app reads it. Mongo ids
// arrive as `_id` on lean documents; `docId()` reads either.

export type DocumentType = "pdf" | "epub" | "docx" | "pptx" | "md" | "txt" | "djvu" | "arxiv" | "web";
/** pending → parsing → chunking → embedding → ready | failed */
export type DocumentStatus = "pending" | "parsing" | "chunking" | "embedding" | "ready" | "failed";

export const PROCESSING: readonly DocumentStatus[] = ["pending", "parsing", "chunking", "embedding"];

export interface NPDocument {
  _id?: string;
  id?: string;
  title: string;
  subtitle?: string;
  type: DocumentType | string;
  status: DocumentStatus | string;
  /** INGEST progress 0–1 (not reading progress). */
  progress?: number;
  pageCount?: number;
  wordCount?: number;
  /** Reading progress 0–1, joined from ReadingSession by GET /api/documents. */
  readingProgress?: number;
  lastReadAt?: string | null;
  /** When the last word was reached, or it was marked as finished. */
  finishedAt?: string | null;
  createdAt?: string;
  ingestError?: string;
  ingestStage?: string;
  /** Changes when the text does (a note edited, a document processed again). */
  ingestFinishedAt?: string | null;
  meta?: { authors?: string[]; year?: number };
  /** GET /documents/:id/cover has a picture. */
  hasCover?: boolean;
  file?: { sizeBytes?: number };
}

export const docId = (d: { _id?: string; id?: string }): string => String(d._id ?? d.id ?? "");

export interface TocEntry {
  title: string;
  order?: number;
  /** Index into the paragraphs of DocumentText.text (split on blank lines). */
  startParagraph?: number | null;
  startPage?: number | null;
}

export interface DocumentText {
  id: string;
  title: string;
  text: string;
  pageCount?: number;
  wordCount?: number;
  toc: TocEntry[];
  pageMap: { page: number; startParagraph: number }[];
  source?: "chunks" | "raw-file";
}

export interface ReadingProgress {
  progress: number | null;
  lastWordIndex: number | null;
  lastPage: number | null;
  lastOpenedAt: string | null;
  /** When the person was at that place (lastOpenedAt on older servers). */
  positionAt?: string | null;
}

export interface Citation {
  chunkId?: string;
  page?: number;
  sectionHeading?: string;
  excerpt?: string;
}

export interface QueryAnswer {
  answer: string;
  citations: Citation[];
  threadId?: string;
  mode?: "rag" | "fallback";
  model?: string;
  provider?: string;
  chunksUsed?: number;
  /** The question was about the person: the server's careful reply, no model. */
  crisis?: boolean;
}

export interface ChatMessage {
  _id?: string;
  id?: string;
  role: "user" | "assistant" | "system";
  content: string;
  citations?: Citation[];
  threadId?: string;
  createdAt?: string;
}

// ---- study tools: POST /api/documents/:id/{summarize|quiz|cheatsheet|explain|flashcards} ----

/** How deep a summary or an explanation goes. */
export type StudyDepth = "quick" | "intuitive" | "comprehensive";
export type QuizDifficulty = "mixed" | "easy" | "hard";

/** Summary, quiz, cheat sheet and explain share Ask's envelope; `answer` is Markdown. */
export interface StudyAnswer {
  answer: string;
  citations: Citation[];
  threadId?: string;
  model?: string;
  provider?: string;
  depth?: string;
  count?: number;
  difficulty?: string;
  chunksUsed?: number;
}

export interface Flashcard {
  front: string;
  back: string;
}

export interface FlashcardsReply {
  cards: Flashcard[];
  count?: number;
  threadId?: string;
  model?: string;
  provider?: string;
  chunksUsed?: number;
}

export interface EpubManifest {
  id: string;
  title: string;
  spine: { href: string; title?: string | null; words: number }[];
  totalWords?: number;
  toc: EpubTocNode[];
  pageList: { page: string | number; chapter: number | null; word: number }[];
  meta?: { title?: string | null; authors?: string[]; language?: string | null };
}

export interface EpubTocNode {
  title: string;
  /** Spine index; null when the entry points nowhere in the book. */
  chapter: number | null;
  word: number;
  children?: EpubTocNode[];
}

/** GET /documents/:id/epub-search */
export interface EpubHits {
  q: string;
  hits: { chapter: number; start: number; end: number; before: string; match: string; after: string }[];
  more: boolean;
}

/** POST /documents/:id/recap: what came before the place. */
export interface Recap {
  where: string;
  points: string[];
  terms: { term: string; meaning: string }[];
}

export interface PalBreakdown {
  steps: string[];
  provider?: string;
  model?: string;
  /** The task sounded like a crisis: no steps, the server's careful reply instead. */
  crisis?: boolean;
  reply?: string;
}

/** POST /api/pal/chat `context` — only what helps a short reply. */
export interface PalChatContext {
  state: "green" | "yellow" | "red" | null;
  /** "HH:MM" */
  localTime: string;
  nextAnchor: { title: string; at: string; inMinutes: number } | null;
  minimumDay: string[];
  palName?: string;
  talkStyle?: string;
  people?: boolean;
}

export interface PalChatReply {
  reply: string;
  /** The server answered with its fixed careful reply (a crisis-sounding message). */
  crisis: boolean;
  provider?: string;
  model?: string;
}

export interface AuthConfig {
  localMode: boolean;
  signup: "invite" | "open" | "closed";
}
