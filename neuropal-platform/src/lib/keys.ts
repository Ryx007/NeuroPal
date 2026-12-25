// Web Storage keys. Kept free of React imports so server code (the inline
// no-flash script in the root layout) can use them.
export const APPEARANCE_KEY = "np.appearance.v1";
// Pre-computed attributes + CSS variables for the inline no-flash script.
export const APPEARANCE_CSS_KEY = "np.appearance.css.v1";
export const LEARN_PREFS_KEY = "np.learn.v1";
export const API_BASE_KEY = "np.apiBase";
export const SESSION_KEY = "np.session";
// The signed-in account's own things (lib/neuropal/localData.ts clears and
// moves them): whose they are, the day, the talk with Pal, "Sit with me", the
// flashcards, the newest reading place.
export const OWN = {
  owner: "np.app.owner.v1",
  day: "np.app.day.v1",
  chat: "np.app.palchat.v1",
  sit: "np.app.palsit.v1",
  decks: "np.app.studydecks.v1",
  place: "np.app.place.v1",
} as const;
/** Places and marks of a tab that is signed in for itself only, until the server has them (lib/neuropal/offline.ts). */
export const WAITING_KEY = "np.app.waiting.v1";
