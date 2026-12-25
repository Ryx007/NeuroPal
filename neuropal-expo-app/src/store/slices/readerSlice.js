import { createSlice } from "@reduxjs/toolkit";

import { normalizeReaderSettings } from "../../reader-core/index";
import { hydrateUi } from "./uiSlice";

// What the rest of the app may know about reading, and what is kept of it
// (store/persist.js). The open document itself (its words, the place, the voice,
// marks, search) is src/reader/session.js: a spoken word changes nothing here.
//
//   docId     the document in the reader, or null
//   playing   the voice is reading it aloud
//   settings  how the page looks; null = never changed (src/reader/settings.js)
//   messages  questions and answers: { id, documentId, question, answer, sources, at }

const initialState = { docId: null, playing: false, settings: null, messages: [] };
const MOST_MESSAGES = 200;

// Version 4 kept no document with a question, but its paragraph has it inside.
const documentOf = (m) => m.documentId || /^doc-(.+?)(?:-s-\d+)?-\d+$/.exec(m.paragraphId || "")?.[1] || null;

// Version 4 kept how the page looks with the app's settings, under its own names.
// Its first font, Inter, is the skin's own now.
const settingsOfVersion4 = ({ readerFont, fontSize, lineSpacing, readerMargin }) =>
  normalizeReaderSettings({
    font: { atkinson: "atkinson", dyslexic: "dyslexic", lora: "serif", fraunces: "serif" }[readerFont],
    size: fontSize,
    lineHeight: lineSpacing,
    margins: readerMargin <= 16 ? "narrow" : readerMargin >= 36 ? "wide" : "normal",
  });

const readerSlice = createSlice({
  name: "reader",
  initialState,
  reducers: {
    hydrateReader(state, action) {
      const { settings, messages } = action.payload || {};
      if (settings) state.settings = settings;
      if (Array.isArray(messages)) {
        state.messages = messages
          .filter((m) => m?.answer && documentOf(m))
          .map((m) => ({ id: m.id, documentId: documentOf(m), question: m.question, answer: m.answer, sources: m.sources || [], at: m.at, ...(m.crisis ? { crisis: true } : {}) }));
      }
    },
    setReader(state, action) {
      Object.assign(state, action.payload);
    },
    addAnswer(state, action) {
      state.messages.push(action.payload);
      if (state.messages.length > MOST_MESSAGES) state.messages.splice(0, state.messages.length - MOST_MESSAGES);
    },
    /** The questions about a document go with it, or when the person clears them. */
    forgetAnswers(state, action) {
      state.messages = state.messages.filter((m) => m.documentId !== action.payload);
    },
  },
  extraReducers: (builder) => {
    builder.addCase(hydrateUi, (state, { payload }) => {
      if (!state.settings && payload?.readerFont) state.settings = settingsOfVersion4(payload);
    });
  },
});

export const { hydrateReader, setReader, addAnswer, forgetAnswers } = readerSlice.actions;

export default readerSlice.reducer;
