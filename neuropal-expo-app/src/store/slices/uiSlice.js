import { createSlice } from "@reduxjs/toolkit";

const initialState = {
  theme: "dark",
  accent: "ruby",
  readerFont: "inter",
  readerLayout: "split",
  fontSize: 20,
  lineSpacing: 1.7,
  // Issue 1 — EPUB page margin (px). Only the EPUB reader consumes it; the
  // text reader keeps its fixed layout padding.
  readerMargin: 24,
  wpm: 225,
  voice: "soft",
  // P1 — how TTS handles equations: 'off' (skip silently), 'placeholder'
  // (say "equation"), 'aloud' (rule-based LaTeX→speech).
  speakEquations: "placeholder",
  // The phone's voices chosen for reading: language → voice identifier, like
  // { en: "…", it: "…" }. A language that isn't here has the phone's own voice.
  voices: {},
  // Up to version 4: one voice for every language. VoicePicker puts it under its own.
  voiceId: null,
  // "Reduce motion" (Settings), for either skin. On,
  // every motion level becomes Still, exactly like the phone's own
  // reduce-motion setting (ThemeProvider), so it works when that is off.
  reduceMotion: false,
};

const uiSlice = createSlice({
  name: "ui",
  initialState,
  reducers: {
    hydrateUi(state, action) {
      for (const key of Object.keys(initialState)) if (action.payload?.[key] !== undefined) state[key] = action.payload[key];
    },
    setTheme(state, action) {
      state.theme = action.payload;
    },
    setAccent(state, action) {
      state.accent = action.payload;
    },
    setReaderFont(state, action) {
      state.readerFont = action.payload;
    },
    setReaderLayout(state, action) {
      state.readerLayout = action.payload;
    },
    setFontSize(state, action) {
      state.fontSize = action.payload;
    },
    setLineSpacing(state, action) {
      state.lineSpacing = action.payload;
    },
    setReaderMargin(state, action) {
      state.readerMargin = action.payload;
    },
    setWpm(state, action) {
      state.wpm = action.payload;
    },
    setVoice(state, action) {
      state.voice = action.payload;
    },
    // { lang, id }; no id: that language has the phone's own voice again.
    pickVoice(state, action) {
      const { lang, id } = action.payload;
      if (id) state.voices[lang] = id;
      else delete state.voices[lang];
      if (id === state.voiceId) state.voiceId = null;
    },
    setSpeakEquations(state, action) {
      state.speakEquations = action.payload;
    },
    setReduceMotion(state, action) {
      state.reduceMotion = Boolean(action.payload);
    },
  },
});

export const {
  hydrateUi,
  pickVoice,
  setAccent,
  setFontSize,
  setLineSpacing,
  setReaderFont,
  setReaderLayout,
  setReaderMargin,
  setReduceMotion,
  setTheme,
  setVoice,
  setSpeakEquations,
  setWpm,
} = uiSlice.actions;

export default uiSlice.reducer;
