import axios from "axios";
import { Platform } from "react-native";

import {
  apiConfigured,
  apiHost,
  baseUrl,
  getHeaders,
  hostOf,
  isCurrentSession401,
  notifyUnauthorized,
  recheckApi,
  subscribeApi,
} from "../store/ApiLink";
import { CRISIS_REPLY, looksLikeOwnCrisis } from "./crisis";

// Mock mode is OPT-IN ONLY via EXPO_PUBLIC_USE_MOCK=true — it exists so the
// UI can be developed with no backend on the LAN. It is never a silent
// fallback: with the flag off, a missing or unreachable backend is a visible
// error, not fabricated data.
export const USE_MOCK = process.env.EXPO_PUBLIC_USE_MOCK === "true";

export const apiClient = axios.create({
  baseURL: baseUrl || undefined,
  timeout: 20000,
  headers: {
    "Content-Type": "application/json",
  },
});

// ApiLink's health probe may switch the active host (MagicDNS ↔ LAN IP);
// the instance captured baseURL at create(), so follow the switch.
subscribeApi(() => {
  apiClient.defaults.baseURL = baseUrl || undefined;
});

// Each request carries the session of the server it goes to, whatever address
// the app has moved on to meanwhile.
apiClient.interceptors.request.use(async (config) => {
  const headers = await getHeaders(config.baseURL);
  config.headers = { ...config.headers, ...headers };
  return config;
});

// Requests that run in the background and must never interrupt the person
// (day sync, docs/DAY-SYNC.md §8 "Failures"): the 401 rule below leaves
// them alone. Their caller stops on its own, and the next ordinary request
// ends the session as usual.
const BACKGROUND = "npBackground";

// A 401 from any data call means the session is gone (expired, revoked, or
// this is a different server) — route to sign-in instead of failing
// screen by screen. The sign-in calls themselves report their own 401s.
apiClient.interceptors.response.use(
  (response) => response,
  async (error) => {
    const url = String(error?.config?.url || "");
    if (error?.response?.status === 401 && !error?.config?.[BACKGROUND] && !/(^|\/)auth\//.test(url)) {
      if (await isCurrentSession401(error).catch(() => true)) notifyUnauthorized(hostOf(error.config?.baseURL));
    }
    return Promise.reject(error);
  }
);

function assertConfigured() {
  if (!apiConfigured) throw new Error("No server address is set. Add one in Settings, under Advanced.");
}

// What went wrong and what to do, in one sentence.
export function describeNetworkError(error) {
  if (error?.response) {
    const said = String(error.response.data?.error || "").trim();
    if (said) return `${said.charAt(0).toUpperCase()}${said.slice(1)}${/[.!?…]$/.test(said) ? "" : "."}`;
    return `The server couldn’t do that (${error.response.status}). Try again in a moment.`;
  }
  if (error?.code === "ECONNABORTED") return "The server took too long to answer. It may still be working; try again in a moment.";
  if (error?.request || error?.code === "ERR_NETWORK") {
    // No answer at all: this may be the wrong address for where the phone is
    // now. The next try can use another one.
    recheckApi();
    return "Can’t reach the server. Check your connection and try again.";
  }
  return error?.message || "Something went wrong. Try again.";
}

/**
 * What the document calls throw: `message` is words for the person, `status`
 * the server's answer (0 = none came: `offline`), `data` what came with it.
 */
export function failure(error) {
  if (error?.name === "CanceledError" || error?.code === "ERR_CANCELED") return Object.assign(new Error("Cancelled"), { cancelled: true, status: -1 });
  if (error && typeof error.status === "number" && "offline" in error) return error; // said before
  const status = error?.response?.status ?? 0;
  const none = !error?.response && Boolean(error?.request || error?.code);
  return Object.assign(new Error(describeNetworkError(error)), { status: none || status ? status : -1, offline: none, data: error?.response?.data ?? null });
}

const seg = (s) => encodeURIComponent(String(s));

async function ask(method, url, { body, ...config } = {}) {
  assertConfigured();
  try {
    return (await apiClient.request({ method, url, data: body, ...config })).data;
  } catch (error) {
    throw failure(error);
  }
}

function buildMockAnswer(question, excerpt) {
  const snippet = excerpt ? excerpt.slice(0, 220) : "";

  if (/summaris|summary|plain language/i.test(question)) {
    return {
      answer: `[MOCK] In plain language: ${snippet || "this passage"} is describing a calmer reading environment that reduces cognitive load and helps the reader stay with the material.`,
      citations: ["mock"],
    };
  }

  return {
    answer: `[MOCK] EXPO_PUBLIC_USE_MOCK is on, so this answer is fabricated. The key idea in the selected passage is that synchronized reading, gentler formatting, and reduced sensory friction can make hard material easier to stay with. Source excerpt: "${snippet}"`,
    citations: ["mock"],
  };
}

// { page, sectionHeading, excerpt }: the reader goes to the passage.
const sourcesOf = (citations) => (Array.isArray(citations) ? citations.filter((c) => c && typeof c === "object").map(({ page = null, sectionHeading = "", excerpt = "" }) => ({ page, sectionHeading, excerpt })) : []);

export async function askReaderQuestion({
  documentId,
  paragraphId,
  question,
  excerpt,
  kind, // 'explain' routes to the passage-grounded endpoint
}) {
  // Someone writing about themselves gets the careful answer and the numbers to
  // call (`crisis: true` → <CrisisAnswer/>); it is not sent anywhere.
  if (looksLikeOwnCrisis(question)) return { answer: CRISIS_REPLY, citations: [], crisis: true };
  if (USE_MOCK) {
    return buildMockAnswer(question, excerpt);
  }
  assertConfigured();

  const isExplain = kind === "explain" && excerpt;
  const url = isExplain
    ? `documents/${documentId}/explain`
    : `documents/${documentId}/query`;
  const body = isExplain
    ? { passage: excerpt, depth: "intuitive" }
    : { question };

  let data;
  try {
    ({ data } = await apiClient.post(
      url,
      body,
      // Retrieval + LLM reasoning is slow — the backend allows provider=
      // ollama up to 5 min, so the client ceiling must not undercut it.
      { timeout: 300000 }
    ));
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }

  if (!data || typeof data.answer !== "string") {
    throw new Error("Backend returned an unexpected response (no answer).");
  }

  return {
    answer: data.answer,
    citations: sourcesOf(data.citations),
    provider: data.provider,
    mode: data.mode,
  };
}

// Phase 4 study material — POST /api/documents/:id/{summarize|quiz|cheatsheet}.
// Returns { answer (Markdown), citations, model, provider }.
export async function requestStudyMaterial(documentId, kind, opts = {}) {
  if (USE_MOCK) {
    return {
      answer: `[MOCK] ${kind} would be generated here from the real backend.`,
      citations: [],
    };
  }
  assertConfigured();

  let data;
  try {
    ({ data } = await apiClient.post(
      `documents/${documentId}/${kind}`,
      opts,
      // Whole-document features over a book + LLM can take a while.
      { timeout: 300000 }
    ));
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }

  if (!data || typeof data.answer !== "string") {
    throw new Error("Backend returned an unexpected response (no answer).");
  }

  return {
    answer: data.answer,
    citations: sourcesOf(data.citations),
    model: data.model,
    provider: data.provider,
  };
}

// Sends a picked file (expo-document-picker) to POST /api/documents/upload and
// returns the new document. `onProgress` gets 0…1; `signal` stops it.
//
// On a phone the file is streamed by the system's own uploader: a FormData file
// never leaves the device through XHR there.
export async function uploadDocument(asset, { onProgress = () => {}, signal } = {}) {
  assertConfigured();
  const title = (asset.name || "").replace(/\.[^.]+$/, "");

  if (Platform.OS === "web") {
    const file = asset.file || (await (await fetch(asset.uri)).blob());
    const form = new FormData();
    form.append("file", file, asset.name || "upload");
    if (title) form.append("title", title);
    return ask("post", "documents/upload", {
      body: form,
      signal,
      headers: { "Content-Type": undefined }, // the browser writes the boundary
      timeout: 10 * 60 * 1000,
      onUploadProgress: (e) => e.total && onProgress(e.loaded / e.total),
    });
  }

  const FileSystem = require("expo-file-system/legacy");
  const base = baseUrl; // the session below belongs to this address
  const task = FileSystem.createUploadTask(
    `${base}documents/upload`,
    asset.uri,
    {
      httpMethod: "POST",
      uploadType: FileSystem.FileSystemUploadType.MULTIPART,
      fieldName: "file",
      mimeType: asset.mimeType || "application/octet-stream",
      parameters: title ? { title } : {},
      headers: { Accept: "application/json", ...(await getHeaders(base)) },
    },
    (e) => e.totalBytesExpectedToSend > 0 && onProgress(e.totalBytesSent / e.totalBytesExpectedToSend)
  );
  const stop = () => task.cancelAsync().catch(() => {});
  signal?.addEventListener("abort", stop, { once: true });
  let result;
  try {
    result = await task.uploadAsync();
  } catch (error) {
    if (signal?.aborted) throw Object.assign(new Error("Cancelled"), { cancelled: true, status: -1 });
    recheckApi();
    throw Object.assign(new Error("Can’t reach the server. Check your connection and try again."), { status: 0, offline: true });
  } finally {
    signal?.removeEventListener("abort", stop);
  }
  if (signal?.aborted || !result) throw Object.assign(new Error("Cancelled"), { cancelled: true, status: -1 });
  let data = null;
  try {
    data = JSON.parse(result.body);
  } catch {
    // a proxy's page
  }
  if (result.status >= 200 && result.status < 300 && data) return data;
  if (result.status === 401) notifyUnauthorized(hostOf(base));
  throw failure({ response: { status: result.status, data } });
}

// POST /api/documents/:id/flashcards → { cards: [{front, back}], ... }
export async function requestFlashcards(documentId, count = 15) {
  if (USE_MOCK) {
    return {
      cards: [
        { front: "[MOCK] What is mock mode?", back: "Bundled fake data — no backend involved." },
      ],
    };
  }
  assertConfigured();
  try {
    const { data } = await apiClient.post(
      `documents/${documentId}/flashcards`,
      { count },
      { timeout: 300000 }
    );
    if (!Array.isArray(data?.cards) || data.cards.length === 0) {
      throw new Error("Backend returned no flashcards.");
    }
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// ---- Paper search (arXiv + Semantic Scholar) -------------------------------

// GET /api/search/papers → { query, results:[{source,id,title,authors,year,
// venue,abstract,pdfUrl,url,citationCount}], warnings:[] }
export async function searchPapersApi(q, source = "all") {
  if (looksLikeOwnCrisis(q)) return { query: q, results: [], warnings: [], crisis: true };
  assertConfigured();
  try {
    const { data } = await apiClient.get("search/papers", {
      params: { q, source },
      timeout: 30000,
    });
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// POST /api/search/papers/import — download the paper's PDF into the library
// and start ingest. Returns the created Document.
export async function importPaperApi(paper) {
  assertConfigured();
  try {
    const { data } = await apiClient.post(
      "search/papers/import",
      {
        title: paper.title,
        pdfUrl: paper.pdfUrl,
        source: paper.source,
        authors: paper.authors,
        year: paper.year,
        id: paper.id,
      },
      // download on the backend side can take a while for big PDFs
      { timeout: 180000 }
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// POST /api/viz/spec — AI-generated visualization spec for the Visualizer.
// Returns { title, blurb, sliders, drawJs, model, provider } — OR
// { template: '<id>' } when the prompt matched a verified built-in (P5:
// the backend refuses to let the LLM re-derive physics we already have
// correct templates for).
export async function generateVizApi(prompt) {
  if (looksLikeOwnCrisis(prompt)) return { crisis: true };
  assertConfigured();
  try {
    const { data } = await apiClient.post(
      "viz/spec",
      { prompt },
      // LLM generation of ~100 lines of canvas code takes a while
      { timeout: 300000 }
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// ---- Saved simulations (P5) -------------------------------------------------

export async function listSimulationsApi() {
  if (USE_MOCK) return [];
  assertConfigured();
  try {
    const { data } = await apiClient.get("simulations");
    return Array.isArray(data) ? data : [];
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// payload: { title, kind:'template'|'ai', templateId?, spec? }
export async function saveSimulationApi(payload) {
  assertConfigured();
  try {
    const { data } = await apiClient.post("simulations", payload);
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

export async function deleteSimulationApi(id) {
  assertConfigured();
  try {
    await apiClient.delete(`simulations/${id}`);
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// ---- documents (docs/READER-UX.md §6) ------------------------------------------

export const listDocuments = () => ask("get", "documents", { timeout: 30000 });
export const getDocument = (id, signal) => ask("get", `documents/${seg(id)}`, { signal });
export const renameDocument = (id, title) => ask("patch", `documents/${seg(id)}`, { body: { title } });
export const deleteDocument = (id) => ask("delete", `documents/${seg(id)}`);
/** Process it again; a failed one goes on where it stopped. */
export const reingestDocument = (id) => ask("post", `documents/${seg(id)}/reingest`, { body: {} });

/** The source of a Markdown or text document: { text } */
export const getSource = (id) => ask("get", `documents/${seg(id)}/raw`, { timeout: 30000 });
/** Its new text; the document is processed again. */
export const saveSource = (id, text) => ask("put", `documents/${seg(id)}/raw`, { body: { text }, timeout: 60000 });

/** { text, title, toc, pageMap, pageCount }; 409 while it is being prepared. */
export const getText = (id, signal) => ask("get", `documents/${seg(id)}/text`, { signal, timeout: 60000 });

/** { progress, lastWordIndex, lastPage, positionAt, lastOpenedAt … } */
export const getProgress = (id, signal) => ask("get", `documents/${seg(id)}/progress`, { signal, timeout: 15000 });
/** Answers with the place that holds now: a newer one from another device wins. */
export const saveProgress = (id, body) => ask("patch", `documents/${seg(id)}/progress`, { body, timeout: 15000 });

/** Send what changed in bookmarks and highlights (at most 500); answers with the whole list. */
export const syncMarks = (id, items) => ask("post", `documents/${seg(id)}/annotations/sync`, { body: { items }, timeout: 30000 });

/** A reminder of what comes before this place, never of what comes after. */
export const getRecap = (id, place, signal) => ask("post", `documents/${seg(id)}/recap`, { body: place, signal, timeout: 120000 });

export const getManifest = (id, signal) => ask("get", `documents/${seg(id)}/epub-manifest`, { signal, timeout: 30000 });
export const searchBook = (id, q, signal) => ask("get", `documents/${seg(id)}/epub-search`, { params: { q }, signal, timeout: 30000 });

// ---- document tickets --------------------------------------------------------
// GET /documents/:id/ticket → { ticket, expiresAt }: a 12-hour read pass for ONE
// document, for what can't send a header (a book's pictures and styles, page
// pictures). null where the server needs none (single-user, or older than
// tickets). Kept per document and host until an hour before it ends.
const tickets = new Map(); // `${host}|${id}` → { ticket, until } | { asked: Promise }

// Tickets belong to a session: dropped at sign-out, "sign out everywhere" and a
// new password, or old ones would be refused until the app restarts.
export function clearDocTickets() {
  tickets.clear();
}

/** `fresh`: the one we had was refused. Rejects when the server can't be asked. */
export async function ticketFor(id, fresh = false) {
  const key = `${apiHost}|${id}`;
  const hit = tickets.get(key);
  if (!fresh && hit?.asked) return hit.asked;
  if (!fresh && hit?.until > Date.now()) return hit.ticket;
  const mine = {};
  mine.asked = ask("get", `documents/${seg(id)}/ticket`, { timeout: 15000 })
    .then(
      (r) => {
        const ends = Date.parse(r?.expiresAt || "");
        return { ticket: r?.ticket || null, until: Number.isFinite(ends) ? ends - 60 * 60 * 1000 : Date.now() + 60 * 60 * 1000 };
      },
      (e) => {
        if (e.status === 404) return { ticket: null, until: Date.now() + 10 * 60 * 1000 };
        throw e;
      }
    )
    .then(
      (got) => {
        if (tickets.get(key) === mine) tickets.set(key, got);
        return got.ticket;
      },
      (e) => {
        if (tickets.get(key) === mine) tickets.delete(key);
        throw e;
      }
    );
  tickets.set(key, mine);
  return mine.asked;
}

/** A page of a PDF as a picture. */
export function pageImageUrl(id, page, ticket) {
  return `${baseUrl}documents/${seg(id)}/page/${page}${ticket ? `?t=${seg(ticket)}` : ""}`;
}

// What the phone's own downloader fetches: the address, and the session it needs.
async function fileRequest(id, rest) {
  const base = baseUrl;
  return { url: `${base}documents/${seg(id)}/${rest}`, headers: await getHeaders(base) };
}
export const coverRequest = (id, width) => fileRequest(id, `cover?w=${width}`);
export const bookFileRequest = (id, href) => fileRequest(id, `epub/${bookPath(href)}`);

/** One path in a book, each part encoded ("OEBPS/Text/ch 1.xhtml"). */
export const bookPath = (href) =>
  href
    .split("/")
    .filter((s) => s && s !== "." && s !== "..")
    .map(seg)
    .join("/");

/** Where a book's files are; the ticket is in the path, so what they name inherits it. */
export const bookUrl = (id, href, ticket) => `${baseUrl}documents/${seg(id)}/epub/${ticket ? `t/${seg(ticket)}/` : ""}${bookPath(href)}`;

/** The folder a chapter's own addresses start from. */
export function chapterBase(id, href, ticket) {
  const folder = href.includes("/") ? href.slice(0, href.lastIndexOf("/")) : "";
  return `${bookUrl(id, folder, ticket)}${folder ? "/" : ""}`;
}

/** A text file of a book (a chapter, a style sheet), exactly as it is. */
export const getBookText = (id, href, signal) =>
  ask("get", `documents/${seg(id)}/epub/${bookPath(href)}`, { signal, timeout: 30000, responseType: "text", transformResponse: [(d) => d] });

// ---- Day sync (docs/DAY-SYNC.md) --------------------------------------------
// Used by services/daySync.js, which needs the HTTP status to decide what to
// do (401 stop, 404 or another 4xx stop until the next start, 5xx/offline
// retry later), so these reject with the axios error itself, never a
// toast-ready message.

// POST /api/me/day/sync — every section the app knows → the merged day.
// A background request: its 401 never signs anyone out (BACKGROUND). It
// carries `isCurrentSession()`, true while the session that got the 401 is
// still the one stored: a late 401 for a token since replaced (signed in
// again, a new password) must not stop sync for the new session, and a stop
// ends once another session is stored.
export async function syncDayApi(body) {
  assertConfigured();
  try {
    const { data } = await apiClient.post("me/day/sync", body, { timeout: 20000, [BACKGROUND]: true });
    return data;
  } catch (error) {
    if (error?.response?.status === 401) error.isCurrentSession = () => isCurrentSession401(error);
    throw error;
  }
}
