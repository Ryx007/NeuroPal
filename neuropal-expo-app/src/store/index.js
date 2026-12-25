import { configureStore } from "@reduxjs/toolkit";

import { rootReducer } from "./reducer";

export const appStore = configureStore({
  reducer: rootReducer,
  // The development checks walk the whole state after every action; pages of ink
  // are left out, or drawing in a development build crawls.
  middleware: (getDefault) =>
    getDefault({
      immutableCheck: { ignoredPaths: ["notes.items"] },
      serializableCheck: { ignoredPaths: ["notes.items"], ignoreActions: true },
    }),
});
