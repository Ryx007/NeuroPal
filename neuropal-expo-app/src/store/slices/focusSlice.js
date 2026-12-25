import { createSlice } from "@reduxjs/toolkit";

import { localDate } from "../../services/dayModel";

// The focus timer. `endsAt` is a moment (epoch ms), so the time left is worked
// out from the clock and survives anything the app does; paused, `leftMs` keeps
// what was left. Its alarm follows from this (services/alarms.js).

const initialState = {
  running: false,
  phase: "work", // "work" | "break"
  endsAt: null,
  leftMs: null,
  workMin: 25,
  breakMin: 5,
  // Blocks finished on the day `doneOn`; any other day has none yet.
  cyclesDone: 0,
  doneOn: null,
};

const idle = { running: false, endsAt: null, leftMs: null };

function complete(state, at) {
  if (state.phase === "work") {
    const day = localDate(new Date(at));
    state.cyclesDone = state.doneOn === day ? state.cyclesDone + 1 : 1;
    state.doneOn = day;
  }
  Object.assign(state, idle, { phase: state.phase === "work" ? "break" : "work" });
}

const minutes = (v) => Math.max(1, Math.min(600, Math.round(v)));

const focusSlice = createSlice({
  name: "focus",
  initialState,
  reducers: {
    hydrateFocus(state, action) {
      const saved = action.payload || {};
      for (const key of Object.keys(initialState)) if (saved[key] !== undefined) state[key] = saved[key];
      // It ended while the app was closed.
      if (state.endsAt && state.endsAt <= Date.now()) complete(state, state.endsAt);
    },
    startPhase(state, action) {
      Object.assign(state, { running: true, endsAt: action.payload.endsAt, leftMs: null });
    },
    // Keeps the time that is left; starting again goes on from there.
    pausePhase: {
      reducer(state, action) {
        if (!state.running || !state.endsAt) return;
        Object.assign(state, idle, { leftMs: Math.max(0, state.endsAt - action.payload) });
      },
      prepare: () => ({ payload: Date.now() }),
    },
    phaseCompleted: {
      reducer: (state, action) => complete(state, action.payload),
      prepare: () => ({ payload: Date.now() }),
    },
    // Back to a whole block that hasn't started.
    resetFocus(state) {
      Object.assign(state, idle, { phase: "work" });
    },
    setDurations(state, action) {
      const { workMin, breakMin } = action.payload;
      if (workMin) state.workMin = minutes(workMin);
      if (breakMin) state.breakMin = minutes(breakMin);
      state.leftMs = null;
    },
  },
});

export const { hydrateFocus, startPhase, pausePhase, phaseCompleted, resetFocus, setDurations } = focusSlice.actions;

/** Finished blocks today. */
export const blocksToday = (focus, now = new Date()) => (focus.doneOn === localDate(now) ? focus.cyclesDone : 0);

/** Milliseconds left of the block: running, paused or not started. */
export function focusLeft(focus, now = Date.now()) {
  if (focus.running && focus.endsAt) return Math.max(0, focus.endsAt - now);
  return focus.leftMs ?? (focus.phase === "work" ? focus.workMin : focus.breakMin) * 60000;
}

export default focusSlice.reducer;
