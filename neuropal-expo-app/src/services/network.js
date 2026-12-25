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

// Backend citations are objects ({ chunkId, page, excerpt }); the reader UI
// renders short string chips. Deduped since several chunks often share a page.
function formatCitations(citations) {
  if (!Array.isArray(citations)) return [];
  const labels = citations.map((c, i) => {
    if (typeof c === "string") return c;
    if (c && typeof c === "object" && c.page != null) return `p. ${c.page}`;
    return `source ${i + 1}`;
  });
  return [...new Set(labels)];
}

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
    citations: formatCitations(data.citations),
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
    citations: formatCitations(data.citations),
    model: data.model,
    provider: data.provider,
  };
}

// Upload a picked document (expo-document-picker asset) to
// POST /api/documents/upload. Returns the created Document.
//
// Native does NOT go through axios/XHR FormData — that path fails with an
// opaque "Network Error" on Android (the RN {uri,name,type} pseudo-file
// never leaves the device). expo-file-system's uploadAsync streams the
// file through the OS's native uploader instead. Web uses the real File
// from the picker in a real FormData, which browsers handle natively.
export async function uploadDocument(asset) {
  if (USE_MOCK) {
    throw new Error("Mock mode is on (EXPO_PUBLIC_USE_MOCK) — uploads are disabled.");
  }
  assertConfigured();

  const title = (asset.name || "").replace(/\.[^.]+$/, "");

  if (Platform.OS === "web") {
    const file = asset.file || (await (await fetch(asset.uri)).blob());
    const formData = new FormData();
    formData.append("file", file, asset.name || "upload");
    if (title) formData.append("title", title);

    let data;
    try {
      ({ data } = await apiClient.post("documents/upload", formData, {
        // Let the browser set the multipart boundary itself.
        headers: { "Content-Type": undefined },
        timeout: 300000,
      }));
    } catch (error) {
      throw new Error(describeNetworkError(error));
    }
    if (!data || !(data._id || data.id)) {
      throw new Error("Upload succeeded but the backend returned no document.");
    }
    return data;
  }

  // Native (Android / iOS)
  const FileSystem = require("expo-file-system/legacy");
  const base = baseUrl; // the session below belongs to this address
  const session = await getHeaders(base);
  let result;
  try {
    result = await FileSystem.uploadAsync(
      `${base}documents/upload`,
      asset.uri,
      {
        httpMethod: "POST",
        uploadType: FileSystem.FileSystemUploadType.MULTIPART,
        fieldName: "file",
        mimeType: asset.mimeType || "application/octet-stream",
        parameters: title ? { title } : {},
        headers: { Accept: "application/json", ...session },
      }
    );
  } catch (error) {
    throw new Error(
      `Upload failed before reaching the backend: ${error?.message || error}. ` +
        `Is the Mac Mini reachable at ${apiHost}?`
    );
  }

  if (result.status < 200 || result.status >= 300) {
    let serverMsg = "";
    try {
      serverMsg = JSON.parse(result.body)?.error || "";
    } catch (e) {
      // non-JSON body
    }
    throw new Error(
      serverMsg
        ? `Backend rejected the upload (${result.status}): ${serverMsg}`
        : `Backend rejected the upload (HTTP ${result.status}).`
    );
  }

  try {
    return JSON.parse(result.body);
  } catch (e) {
    throw new Error("Upload succeeded but the backend response was unreadable.");
  }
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

// ---- Annotations (highlights + bookmarks) ---------------------------------

export async function fetchAnnotationsApi(documentId) {
  if (USE_MOCK) return [];
  assertConfigured();
  try {
    const { data } = await apiClient.get(`documents/${documentId}/annotations`);
    return Array.isArray(data) ? data : [];
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

export async function createAnnotationApi(documentId, payload) {
  assertConfigured();
  try {
    const { data } = await apiClient.post(
      `documents/${documentId}/annotations`,
      payload
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

export async function deleteAnnotationApi(annotationId) {
  assertConfigured();
  try {
    await apiClient.delete(`annotations/${annotationId}`);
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

// ---- Raw markdown/txt editing ----------------------------------------------

export async function fetchRawDocumentApi(documentId) {
  assertConfigured();
  try {
    const { data } = await apiClient.get(`documents/${documentId}/raw`, {
      timeout: 30000,
    });
    return data; // { id, title, type, text }
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

export async function saveRawDocumentApi(documentId, text) {
  assertConfigured();
  try {
    const { data } = await apiClient.put(
      `documents/${documentId}/raw`,
      { text },
      { timeout: 60000 }
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// ---- Reading position (Audible-style resume, D10 backend tandem) -----------

// GET /api/documents/:id/progress → { progress, lastWordIndex, lastPage, ... }
export async function fetchReadingProgressApi(documentId) {
  if (USE_MOCK) return null;
  assertConfigured();
  try {
    const { data } = await apiClient.get(`documents/${documentId}/progress`, {
      timeout: 15000,
    });
    return data;
  } catch (error) {
    // A missing resume point must never block opening the doc — start at 0.
    return null;
  }
}

// PATCH /api/documents/:id/progress — throttled heartbeat from the reader.
// Fire-and-forget: a dropped heartbeat just means a slightly stale resume.
export async function saveReadingProgressApi(documentId, payload) {
  if (USE_MOCK || !apiConfigured) return;
  try {
    await apiClient.patch(`documents/${documentId}/progress`, payload, {
      timeout: 15000,
    });
  } catch (error) {
    // swallow — position sync is best-effort
  }
}

// PATCH /api/documents/:id — rename from the library.
export async function renameDocument(documentId, title) {
  assertConfigured();
  try {
    const { data } = await apiClient.patch(`documents/${documentId}`, { title });
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// POST /api/documents/:id/reingest — wipe/resume and re-run the pipeline
// (Issue 1: failed docs RESUME from the last committed window; ready docs
// rebuild with the current extractor).
export async function reingestDocumentApi(documentId, forceMath = false) {
  assertConfigured();
  try {
    const { data } = await apiClient.post(
      `documents/${documentId}/reingest`,
      forceMath ? { forceMath: true } : {}
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// DELETE /api/documents/:id — soft-delete (backend keeps the file 30 days).
export async function deleteDocument(documentId) {
  assertConfigured();
  try {
    const { data } = await apiClient.delete(`documents/${documentId}`);
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// URL of a rendered PDF page image (reader "Original pages" view). On a
// signed-in server an <Image> can't always send the session header, so the
// URL carries a document ticket (see fetchDocTicket).
export function documentPageUrl(documentId, page, ticket) {
  const url = `${baseUrl}documents/${documentId}/page/${page}`;
  return ticket ? `${url}?t=${encodeURIComponent(ticket)}` : url;
}

// ---- document tickets --------------------------------------------------------
// GET /api/documents/:id/ticket → { ticket, expiresAt } — a 12-hour read pass
// for ONE document, for requests that can't carry the Authorization header
// (the EPUB WebView's relative subresources, page images). null when the
// server doesn't need one (single-user LOCAL_MODE, or an older server without
// the route). Cached per document and host until an hour before expiry.
const ticketCache = new Map(); // `${host}|${docId}` -> { ticket, until }

// Tickets belong to a session: drop them on sign-out / "sign out everywhere"
// / a password change, or old ones would 401 until the app restarts.
export function clearDocTickets() {
  ticketCache.clear();
}

export async function fetchDocTicket(documentId) {
  if (USE_MOCK || !documentId) return null;
  const key = `${apiHost}|${documentId}`;
  const hit = ticketCache.get(key);
  if (hit && hit.until > Date.now()) return hit.ticket;
  // A dropped connection is retried (twice) — without a pass a signed-in
  // server refuses the book's pictures, styles and page images.
  for (let attempt = 0; attempt < 3; attempt += 1) {
    try {
      const { data } = await apiClient.get(`documents/${documentId}/ticket`, { timeout: 15000 });
      const ticket = data?.ticket || null;
      const expires = Date.parse(data?.expiresAt || "");
      const until = Number.isFinite(expires) ? expires - 60 * 60 * 1000 : Date.now() + 60 * 60 * 1000;
      ticketCache.set(key, { ticket, until });
      return ticket;
    } catch (error) {
      const status = error?.response?.status;
      // 404 = a server from before tickets existed: plain URLs still work there
      if (status === 404) {
        ticketCache.set(key, { ticket: null, until: Date.now() + 10 * 60 * 1000 });
        return null;
      }
      // an answer that won't change on a retry (signed out, not yours…)
      if (status && status !== 429 && status < 500) return null;
      if (attempt < 2) await new Promise((r) => setTimeout(r, attempt === 0 ? 1500 : 4000));
    }
  }
  return null;
}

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

// ---- Issue 1: EPUB dual-representation reader -------------------------------

// GET /api/documents/:id/epub-manifest → { spine, toc (nested), pageList }.
// Available the moment the upload lands — reading never waits for ingest.
export async function fetchEpubManifestApi(documentId) {
  assertConfigured();
  try {
    const { data } = await apiClient.get(`documents/${documentId}/epub-manifest`, {
      timeout: 30000,
    });
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// GET /api/documents/:id/epub/<href> — one spine chapter's raw XHTML. The
// text must arrive VERBATIM (the WebView parses it), so axios's JSON
// auto-parse is disabled.
export async function fetchEpubChapterApi(documentId, href) {
  assertConfigured();
  try {
    const { data } = await apiClient.get(
      `documents/${documentId}/epub/${href}`,
      { timeout: 30000, responseType: "text", transformResponse: [(d) => d] }
    );
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}

// Base URL of a chapter's DIRECTORY inside the epub mount — the <base> tag
// the reader injects so the publisher's relative hrefs (css, images, fonts)
// resolve against the backend.
export function epubChapterBaseUrl(documentId, href, ticket) {
  const dir = href.includes("/") ? href.slice(0, href.lastIndexOf("/") + 1) : "";
  // The ticket sits in the PATH so every relative href inherits it.
  const mount = ticket ? `epub/t/${encodeURIComponent(ticket)}/` : "epub/";
  return `${baseUrl}documents/${documentId}/${mount}${dir}`;
}

// GET /api/documents/:id/text — the reader's TTS source.
// Returns { id, title, text, pageCount, wordCount, source }.
export async function fetchDocumentText(documentId) {
  assertConfigured();
  try {
    const { data } = await apiClient.get(`documents/${documentId}/text`, {
      timeout: 60000,
    });
    return data;
  } catch (error) {
    throw new Error(describeNetworkError(error));
  }
}
