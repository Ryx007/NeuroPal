import { createSelector } from "@reduxjs/toolkit";

import { unfinishedReading } from "../services/palAssistant";

export const selectUiState = (state) => state.ui;
const selectReaderState = (state) => state.reader;

export const selectDocuments = (state) => state.library.docs;
export const selectReaderMessages = (state) => state.reader.messages;
export const selectReaderAsking = (state) => state.reader.asking;

// "Continue reading" on Home: the document read last that isn't finished.
export const selectResumeDocument = createSelector([selectDocuments], unfinishedReading);

export const selectReaderPlayback = createSelector(
  [selectReaderState],
  (reader) => ({
    playing: reader.playing,
    wordIndex: reader.wordIndex,
    totalWords: reader.totalWords,
  })
);

export const selectReaderDoc = createSelector(
  [selectReaderState],
  (reader) => ({
    docId: reader.docId,
    sections: reader.docSections,
    pageMap: reader.docPageMap,
    loading: reader.docLoading,
    error: reader.docError,
  })
);

// No docs[0] fallback (P4): a missing/unknown id must yield undefined — the
// Reader shows its "No document selected" placeholder for that. The old
// silent fallback opened the newest-created document whenever navigation
// arrived without params (the drawer's Reader item wipes them), which read
// as "it opens a book I never picked" and then corrupted that book's
// reading session via the progress heartbeat.
export const selectDocumentById = (state, id) =>
  id ? state.library.docs.find((doc) => doc.id === id) : undefined;
