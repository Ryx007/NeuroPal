import { combineReducers, createAction } from "@reduxjs/toolkit";

import authReducer from "./slices/authSlice";
import flashcardsReducer from "./slices/flashcardsSlice";
import focusReducer from "./slices/focusSlice";
import homeReducer from "./slices/homeSlice";
import libraryReducer from "./slices/librarySlice";
import lookReducer from "./slices/lookSlice";
import notesReducer from "./slices/notesSlice";
import onboardingReducer from "./slices/onboardingSlice";
import palReducer from "./slices/palSlice";
import readerReducer from "./slices/readerSlice";
import remindersReducer from "./slices/remindersSlice";
import uiReducer from "./slices/uiSlice";

/** Someone else is here: everything but the sign-in is as on a new phone… */
export const startOver = createAction("person/startOver");
/** …until their own things are read (store/persist.js). `state.opening` is true in between. */
export const allHere = createAction("person/allHere");

const opening = (state = false, action) => (startOver.match(action) ? true : allHere.match(action) ? false : state);

const parts = combineReducers({
  opening,
  auth: authReducer,
  ui: uiReducer,
  look: lookReducer,
  onboarding: onboardingReducer,
  home: homeReducer,
  library: libraryReducer,
  reader: readerReducer,
  focus: focusReducer,
  reminders: remindersReducer,
  flashcards: flashcardsReducer,
  notes: notesReducer,
  // The Android widget dispatches "pal/openSheet" (see slices/palSlice.js).
  pal: palReducer,
});

export function rootReducer(state, action) {
  return parts(startOver.match(action) && state ? { auth: state.auth } : state, action);
}
