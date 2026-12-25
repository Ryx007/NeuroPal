import { createSlice, current } from "@reduxjs/toolkit";

// The person's documents as the server lists them, kept for a time without it.
// The list changes only where a document did: a card that is the same stays the
// same object, and an answer that says nothing new writes nothing.
//
// Fields: id, title, subtitle, type, status, progress (of preparing),
// ingestStage, ingestError, ingestFinishedAt, pageCount, wordCount, meta.authors,
// readingProgress, lastReadAt, finishedAt, hasCover, createdAt; and from this
// phone chapterTitle, the chapter the place is in.

const initialState = { docs: [] };

/** The server's document as the app keeps it. */
export const documentFrom = (raw) => ({
  ...raw,
  id: String(raw.id || raw._id),
  type: raw.type || "pdf",
  subtitle: raw.subtitle || (raw.meta?.authors || []).join(", "),
  readingProgress: Number(raw.readingProgress) || 0,
});

const same = (a, b) => {
  const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
  for (const k of keys) {
    if (Object.is(a[k], b[k]) || (a[k] ?? null) === (b[k] ?? null)) continue;
    if (typeof a[k] !== "object" || JSON.stringify(a[k]) !== JSON.stringify(b[k])) return false;
  }
  return true;
};

/** What the server says, with what only this phone knows yet. */
function joined(mine, theirs) {
  if (!mine) return theirs;
  const next = { ...theirs, ...(mine.chapterTitle ? { chapterTitle: mine.chapterTitle } : {}) };
  // Read here without a connection: the server hears of it later.
  if ((mine.lastReadAt || "") > (theirs.lastReadAt || "")) Object.assign(next, { lastReadAt: mine.lastReadAt, readingProgress: mine.readingProgress });
  return same(mine, next) ? mine : next;
}

const librarySlice = createSlice({
  name: "library",
  initialState,
  reducers: {
    hydrateLibrary(state, action) {
      if (Array.isArray(action.payload?.docs)) state.docs = action.payload.docs.filter((d) => d?.id);
    },
    /** The server's whole list. */
    setDocuments(state, action) {
      const before = current(state.docs);
      const known = new Map(before.map((d) => [d.id, d]));
      const next = action.payload.map(documentFrom).map((d) => joined(known.get(d.id), d));
      if (next.length !== before.length || next.some((d, i) => d !== before[i])) state.docs = next;
    },
    addDocument(state, action) {
      const doc = documentFrom(action.payload);
      state.docs = [doc, ...state.docs.filter((d) => d.id !== doc.id)];
    },
    updateDocument(state, action) {
      const doc = state.docs.find((d) => d.id === action.payload.id);
      if (doc) Object.assign(doc, action.payload);
    },
    removeDocument(state, action) {
      state.docs = state.docs.filter((d) => d.id !== action.payload);
    },
  },
});

export const { addDocument, hydrateLibrary, removeDocument, setDocuments, updateDocument } = librarySlice.actions;

export default librarySlice.reducer;
