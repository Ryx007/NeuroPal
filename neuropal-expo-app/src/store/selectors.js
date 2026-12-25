import { createSelector } from "@reduxjs/toolkit";

import { unfinishedReading } from "../services/palAssistant";

// "Continue reading": the document read last that isn't finished.
export const selectResumeDocument = createSelector([(state) => state.library.docs], unfinishedReading);
