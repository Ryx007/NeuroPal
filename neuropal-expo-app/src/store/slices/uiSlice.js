import { createSlice } from "@reduxjs/toolkit";

const initialState = {
  // Classic's light and colour; Signal's are in lookSlice.
  theme: "dark",
  accent: "ruby",
  // "Less motion", for either skin: like the phone's own setting, for when that is off.
  reduceMotion: false,

  // Reading aloud, shared by Settings and the reader.
  wpm: 225,
  voice: "soft", // the pitch: soft | natural | deep
  speakEquations: "placeholder", // off | placeholder ("equation") | aloud
  // The phone's voices chosen for reading: language → voice identifier, like
  // { en: "…", it: "…" }. A language that isn't here has the phone's own voice.
  voices: {},

  // From version 4, never set: one voice for every language, until it is known
  // which one it speaks (src/reader/start.js).
  voiceId: null,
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
    setReduceMotion(state, action) {
      state.reduceMotion = Boolean(action.payload);
    },
    setWpm(state, action) {
      state.wpm = action.payload;
    },
    setVoice(state, action) {
      state.voice = action.payload;
    },
    setSpeakEquations(state, action) {
      state.speakEquations = action.payload;
    },
    // { lang, id }; no id: that language has the phone's own voice again.
    pickVoice(state, action) {
      const { lang, id } = action.payload;
      if (id) state.voices[lang] = id;
      else delete state.voices[lang];
      if (id === state.voiceId) state.voiceId = null;
    },
  },
});

export const { hydrateUi, pickVoice, setAccent, setReduceMotion, setSpeakEquations, setTheme, setVoice, setWpm } = uiSlice.actions;

export default uiSlice.reducer;
