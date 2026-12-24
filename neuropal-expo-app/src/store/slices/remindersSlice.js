import { createSlice } from "@reduxjs/toolkit";

// Reminders: [{ id, title, at (epoch ms), category: "reminder" | "medication",
// done, notifiedAt }]. Their alarms follow from this list (services/alarms.js).

const initialState = { items: [] };
const byTime = (a, b) => a.at - b.at;

const remindersSlice = createSlice({
  name: "reminders",
  initialState,
  reducers: {
    hydrateReminders(state, action) {
      if (Array.isArray(action.payload?.items)) state.items = action.payload.items.filter((r) => r && r.id && Number.isFinite(r.at));
    },
    addReminder(state, action) {
      state.items.push(action.payload);
      state.items.sort(byTime);
    },
    removeReminder(state, action) {
      state.items = state.items.filter((r) => r.id !== action.payload);
    },
    toggleReminderDone(state, action) {
      const item = state.items.find((r) => r.id === action.payload);
      if (item) item.done = !item.done;
    },
    // Shown in the open app: never twice.
    markReminderNotified: {
      reducer(state, action) {
        const item = state.items.find((r) => r.id === action.payload.id);
        if (item) item.notifiedAt = action.payload.at;
      },
      prepare: (id) => ({ payload: { id, at: Date.now() } }),
    },
    snoozeReminder: {
      reducer(state, action) {
        const item = state.items.find((r) => r.id === action.payload.id);
        if (!item) return;
        item.at = action.payload.at;
        item.done = false;
        delete item.notifiedAt;
        state.items.sort(byTime);
      },
      prepare: ({ id, minutes }) => ({ payload: { id, at: Date.now() + minutes * 60000 } }),
    },
  },
});

export const { hydrateReminders, addReminder, removeReminder, toggleReminderDone, markReminderNotified, snoozeReminder } = remindersSlice.actions;

export default remindersSlice.reducer;
