// Documents: /api/documents/* (docs/BRAIN.md §4). Owned by the Library +
// Reader + Ask work; add functions freely, keep these signatures.
import type { Session } from "@/lib/api";
import { ApiError, currentBase, currentSession, fileUrl, request, seg } from "./client";
import { endSession, onForget } from "./localData";
import type { Annotation } from "./reader/core";
import type { ChatMessage, DocumentText, EpubHits, EpubManifest, NPDocument, QueryAnswer, ReadingProgress, Recap } from "./types";

export const listDocuments = (q?: string, signal?: AbortSignal) =>
  request<NPDocument[]>("/documents", { query: { q }, signal });

export const getDocument = (id: string, signal?: AbortSignal) => request<NPDocument>(`/documents/${seg(id)}`, { signal });

/** Multipart upload (field `file`, optional `title`); the server starts ingesting at once. */
export function uploadDocument(file: File, title?: string, signal?: AbortSignal) {
  const form = new FormData();
  form.append("file", file, file.name);
  if (title) form.append("title", title);
  return request<NPDocument>("/documents/upload", { method: "POST", body: { form }, signal, timeoutMs: 10 * 60 * 1000 });
}

export const renameDocument = (id: string, title: string, subtitle?: string) =>
  request<NPDocument>(`/documents/${seg(id)}`, { method: "PATCH", body: { json: { title, subtitle } } });

export const deleteDocument = (id: string) => request<unknown>(`/documents/${seg(id)}`, { method: "DELETE" });

export const getText = (id: string, signal?: AbortSignal) =>
  request<DocumentText>(`/documents/${seg(id)}/text`, { signal, timeoutMs: 60000 });

export const getProgress = (id: string, signal?: AbortSignal) =>
  request<ReadingProgress>(`/documents/${seg(id)}/progress`, { signal });

export interface PlaceBody {
  progress?: number;
  lastWordIndex?: number;
  lastPage?: number | null;
  timeSpentSec?: number;
  /** When the person was there: an older place never replaces a newer one. */
  at?: string;
}

/** Answers with the place that holds now (a newer one from another device wins). */
export const saveProgress = (id: string, p: PlaceBody) =>
  request<ReadingProgress>(`/documents/${seg(id)}/progress`, { method: "PATCH", body: { json: p } });

/** Send what changed in bookmarks and highlights (at most 500); answers with the whole list. */
export const syncMarks = (id: string, items: Annotation[], leaving = false) =>
  // (a request that outlives its page may carry 64 KB)
  request<{ items: unknown[] }>(`/documents/${seg(id)}/annotations/sync`, { method: "POST", body: { json: { items } }, keepalive: leaving && items.length < 60 });

export const searchEpub = (id: string, q: string, signal?: AbortSignal) => request<EpubHits>(`/documents/${seg(id)}/epub-search`, { query: { q }, signal });

/** A reminder of what comes before this place, never of what comes after. */
export const getRecap = (id: string, place: { chapter: number; word: number }, signal?: AbortSignal) =>
  request<Recap>(`/documents/${seg(id)}/recap`, { method: "POST", body: { json: place }, signal, timeoutMs: 120000 });

/** Grounded answer with sources. AI calls can take a while. */
export const ask = (id: string, question: string, threadId?: string, signal?: AbortSignal) =>
  request<QueryAnswer>(`/documents/${seg(id)}/query`, {
    method: "POST",
    body: { json: { question, threadId } },
    signal,
    timeoutMs: 120000,
  });

export const chatHistory = (id: string, threadId?: string, signal?: AbortSignal) =>
  request<ChatMessage[]>(`/documents/${seg(id)}/chat`, { query: { threadId }, signal });

/** A 12 h read pass for one document, for loads that can't send a header (null on a local-mode server). */
export const getTicket = (id: string) => request<{ ticket: string | null; expiresAt?: string }>(`/documents/${seg(id)}/ticket`);

export const epubManifest = (id: string, signal?: AbortSignal) =>
  request<EpubManifest>(`/documents/${seg(id)}/epub-manifest`, { signal });

/** Rendered page image (JPEG) of a pdf/arxiv document. */
export const pageImageUrl = (id: string, page: number, ticket: string | null) =>
  fileUrl(`/documents/${seg(id)}/page/${page}`, ticket ? { t: ticket } : undefined);

/** Base for an EPUB's files; the ticket sits in the path so relative hrefs inherit it. */
export const epubBaseUrl = (id: string, ticket: string | null) =>
  fileUrl(ticket ? `/documents/${seg(id)}/epub/t/${seg(ticket)}/` : `/documents/${seg(id)}/epub/`);

// ---- additions (Library + Reader) -------------------------------------------

/** Run the ingest again (a failed one resumes where it stopped). */
export const reingestDocument = (id: string) =>
  request<{ ok: boolean; status: string }>(`/documents/${seg(id)}/reingest`, { method: "POST", body: { json: {} } });

// Tickets belong to one session: a new token (a password change, a refreshed
// token) or another server means new tickets — a ticket from before a
// password change is refused by the server.
const ticketCache = new Map<string, { ticket: string | null; until: number }>();
const ticketsAsked = new Map<string, Promise<string | null>>();
let ticketScope = "";

/** A document ticket, cached until an hour before it expires; `fresh` asks the server again. */
export async function ticketFor(id: string, fresh = false): Promise<string | null> {
  const scope = `${currentBase()}|${currentSession()?.token ?? ""}`;
  if (scope !== ticketScope) {
    forgetTickets();
    ticketScope = scope;
  }
  const hit = ticketCache.get(id);
  if (!fresh && hit && hit.until > Date.now()) return hit.ticket;
  const asked = ticketsAsked.get(id);
  if (!fresh && asked) return asked;
  const p = getTicket(id).then((r) => {
    const ticket = r?.ticket ?? null;
    const expires = Date.parse(r?.expiresAt || "");
    if (ticketScope === scope) {
      ticketCache.set(id, {
        ticket,
        until: Number.isFinite(expires) ? expires - 60 * 60 * 1000 : Date.now() + 60 * 60 * 1000,
      });
    }
    return ticket;
  });
  ticketsAsked.set(id, p);
  try {
    return await p;
  } finally {
    if (ticketsAsked.get(id) === p) ticketsAsked.delete(id);
  }
}

export function forgetTickets() {
  ticketCache.clear();
  ticketsAsked.clear();
}

onForget(forgetTickets);

/** One EPUB entry path, each segment encoded ("OEBPS/Text/ch 1.xhtml"). */
export const epubPath = (href: string) =>
  href
    .split("/")
    .filter((s) => s && s !== "." && s !== "..")
    .map(seg)
    .join("/");

/** The directory URL a chapter's relative links resolve against (ticket in the path). */
export function epubChapterBase(id: string, href: string, ticket: string | null): string {
  const dir = href.includes("/") ? href.slice(0, href.lastIndexOf("/") + 1) : "";
  return `${epubBaseUrl(id, ticket)}${epubPath(dir)}${dir ? "/" : ""}`;
}

/** A file of a book with a fresh ticket when the old one has run out. */
export async function fetchBookFile(id: string, href: string, signal?: AbortSignal): Promise<Response> {
  let ticket = await ticketFor(id);
  let res = await fileResponse(`${epubBaseUrl(id, ticket)}${epubPath(href)}`, ticket ? null : (currentSession()?.token ?? null), signal);
  if (res.status === 401 && ticket) {
    ticket = await ticketFor(id, true);
    res = await fileResponse(`${epubBaseUrl(id, ticket)}${epubPath(href)}`, null, signal);
  }
  if (!res.ok) throw errorFrom(res.status, await res.text(), res.headers.get("Retry-After"));
  return res;
}

/** The document's cover, or null when it has none. */
export async function fetchCover(id: string, width: number, signal?: AbortSignal): Promise<Blob | null> {
  const token = currentSession()?.token ?? null;
  const res = await fileResponse(fileUrl(`/documents/${seg(id)}/cover`, { w: width }), token, signal);
  if (res.status === 404) return null;
  if (!res.ok) {
    applySessionRule(res.status, token);
    throw errorFrom(res.status, await res.text(), res.headers.get("Retry-After"));
  }
  return res.blob();
}

/** One GET for a file, whole: the time limit covers the body too. */
async function fileResponse(url: string, token: string | null, signal?: AbortSignal): Promise<Response> {
  const ctrl = new AbortController();
  const stop = () => ctrl.abort(signal?.reason);
  signal?.addEventListener("abort", stop, { once: true });
  const timer = window.setTimeout(() => ctrl.abort(new DOMException("timeout", "TimeoutError")), 30000);
  try {
    const res = await fetch(url, { headers: token ? { Authorization: `Bearer ${token}` } : undefined, credentials: "omit", referrerPolicy: "no-referrer", signal: ctrl.signal });
    return new Response(await res.blob(), { status: res.status, headers: res.headers });
  } catch (e) {
    if (signal?.aborted) throw e;
    throw new ApiError(ctrl.signal.aborted ? "The server took too long to answer." : "Can’t reach your NeuroPal server right now.", 0);
  } finally {
    window.clearTimeout(timer);
    signal?.removeEventListener("abort", stop);
  }
}

function applySessionRule(status: number, sentToken: string | null) {
  if (status === 401 && sentToken && currentSession()?.token === sentToken) endSession("ended");
}

function errorFrom(status: number, text: string, retryHeader: string | null): ApiError {
  let data: unknown = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = null;
  }
  const env = data as { error?: unknown; retryAfterSec?: unknown } | null;
  const message = typeof env?.error === "string" ? env.error : `The server answered ${status}.`;
  const retry = typeof env?.retryAfterSec === "number" ? env.retryAfterSec : Number(retryHeader) || null;
  return new ApiError(message, status, retry, data);
}

/** Save the resume point while the page is going away (keepalive; best effort). */
export function saveProgressOnExit(id: string, p: PlaceBody) {
  const base = currentBase();
  const session = currentSession();
  if (!base) return;
  try {
    void fetch(`${base}/api/documents/${seg(id)}/progress`, {
      method: "PATCH",
      headers: { "Content-Type": "application/json", Accept: "application/json", ...(session ? { Authorization: `Bearer ${session.token}` } : {}) },
      body: JSON.stringify(p),
      keepalive: true,
      credentials: "omit",
    }).catch(() => {});
  } catch {
    /* the page is closing; the periodic saves already hold most of it */
  }
}

export interface UploadOptions {
  title?: string;
  onProgress?: (loaded: number, total: number) => void;
  signal?: AbortSignal;
  /** The session to upload with (the queue passes the one it checked); default: the current one. */
  session?: Session | null;
}

/** Upload with progress (XMLHttpRequest): same session and error rules as `request`. */
export function uploadWithProgress(file: File, opts: UploadOptions = {}): Promise<NPDocument> {
  return new Promise((resolve, reject) => {
    const session = opts.session !== undefined ? opts.session : currentSession();
    const base = session?.base ?? currentBase();
    if (!base) {
      reject(new ApiError("Connect to your NeuroPal server first.", 0));
      return;
    }
    const sentToken = session?.token ?? null;
    const xhr = new XMLHttpRequest();
    const form = new FormData();
    form.append("file", file, file.name);
    if (opts.title) form.append("title", opts.title);

    const onAbort = () => xhr.abort();
    opts.signal?.addEventListener("abort", onAbort, { once: true });
    const done = () => opts.signal?.removeEventListener("abort", onAbort);

    xhr.open("POST", `${base}/api/documents/upload`);
    xhr.timeout = 10 * 60 * 1000;
    xhr.withCredentials = false;
    xhr.setRequestHeader("Accept", "application/json");
    if (sentToken) xhr.setRequestHeader("Authorization", `Bearer ${sentToken}`);
    xhr.upload.onprogress = (e) => {
      if (opts.onProgress) opts.onProgress(e.loaded, e.lengthComputable ? e.total : file.size);
    };
    xhr.onload = () => {
      done();
      const text = xhr.responseText || "";
      if (xhr.status >= 200 && xhr.status < 300) {
        try {
          resolve(JSON.parse(text) as NPDocument);
        } catch {
          reject(new ApiError("The server’s answer couldn’t be read.", xhr.status));
        }
        return;
      }
      applySessionRule(xhr.status, sentToken);
      reject(errorFrom(xhr.status, text, xhr.getResponseHeader("Retry-After")));
    };
    xhr.onerror = () => {
      done();
      reject(new ApiError("Can’t reach your NeuroPal server right now.", 0));
    };
    xhr.ontimeout = () => {
      done();
      reject(new ApiError("The server took too long to answer.", 0));
    };
    xhr.onabort = () => {
      done();
      reject(new DOMException("The upload was cancelled.", "AbortError"));
    };
    xhr.send(form);
  });
}
