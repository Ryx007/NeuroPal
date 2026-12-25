// Things that count for today: the focus timer, check-ins tapped on the widget,
// the next anchor.
import assert from "node:assert/strict";
import { test } from "node:test";

import { configureStore } from "@reduxjs/toolkit";

import { AsyncStorage, kv, notifyState, settle } from "./stubs.mjs";

const { rootReducer } = await import("../src/store/reducer.js");
const F = await import("../src/store/slices/focusSlice.js");
const { startFocusClock } = await import("../src/services/focusClock.js");
const { createWidgetBridge } = await import("../src/widgets/bridge.js");
const { readSnapshot, recordCheckin } = await import("../src/widgets/storage.js");
const { completeOnboarding } = await import("../src/store/slices/onboardingSlice.js");
const { allHere, startOver } = await import("../src/store/reducer.js");
const { resolveClassicPalette } = await import("../src/theme/tokens/index.js");

const newStore = () => configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
const MIN = 60000;

test("pausing the focus timer keeps the time that is left", (t) => {
  t.mock.timers.enable({ apis: ["Date"], now: new Date(2026, 11, 24, 10, 0) });
  const store = newStore();
  store.dispatch(F.startPhase({ endsAt: Date.now() + 25 * MIN }));
  t.mock.timers.tick(13 * MIN);
  store.dispatch(F.pausePhase());
  t.mock.timers.tick(60 * MIN);
  assert.equal(F.focusLeft(store.getState().focus), 12 * MIN);
  store.dispatch(F.startPhase({ endsAt: Date.now() + F.focusLeft(store.getState().focus) }));
  t.mock.timers.tick(5 * MIN);
  assert.equal(F.focusLeft(store.getState().focus), 7 * MIN);
});

test("a block ends by the clock, counts for its own day, and tomorrow starts at none", async (t) => {
  notifyState.granted = true;
  t.mock.timers.enable({ apis: ["Date", "setTimeout"], now: new Date(2026, 11, 24, 23, 40) });
  const store = newStore();
  const stop = startFocusClock(store);
  store.dispatch(F.startPhase({ endsAt: Date.now() + 15 * MIN }));
  t.mock.timers.tick(15 * MIN);
  const { focus } = store.getState();
  assert.equal(focus.running, false);
  assert.equal(focus.phase, "break");
  assert.equal(F.blocksToday(focus, new Date(2026, 11, 24, 23, 55)), 1);
  assert.equal(F.blocksToday(focus, new Date(2026, 11, 25, 0, 5)), 0);
  stop();
});

test("a block that ended while the app was closed counts for the day it ended on", () => {
  const ended = new Date(2026, 11, 20, 18, 0).getTime();
  const state = F.default(undefined, F.hydrateFocus({ running: true, phase: "work", endsAt: ended, workMin: 25, breakMin: 5, cyclesDone: 2, doneOn: "2026-12-20" }));
  assert.equal(state.cyclesDone, 3);
  assert.equal(state.running, false);
});

test("every check-in tapped on the widget joins the history at its own time", async () => {
  kv.clear();
  const store = newStore();
  await recordCheckin("green", "2026-12-23T08:00:00.000Z");
  await recordCheckin("yellow", "2026-12-23T12:00:00.000Z");
  await recordCheckin("green", "2026-12-23T17:00:00.000Z");
  const bridge = createWidgetBridge({ store, getPalette: () => ({}) });
  await bridge.consumeCheckins().catch(() => {});
  await settle();
  const { checkins, nervousState } = store.getState().home;
  assert.deepEqual(checkins.map((c) => [c.state, c.at.slice(11, 16)]), [["green", "08:00"], ["yellow", "12:00"], ["green", "17:00"]]);
  assert.equal(nervousState, "green");
  assert.equal(await AsyncStorage.getItem("neuropal-widget-checkins"), null);
});

test("the widget: no example anchors before the first steps, nothing while someone else's things are read", async () => {
  kv.clear();
  const store = newStore();
  const bridge = createWidgetBridge({ store, getPalette: () => resolveClassicPalette({ theme: "dark", accent: "ruby" }) });
  await bridge.queueFlush();
  assert.deepEqual((await readSnapshot()).anchorsToday, []);
  store.dispatch(completeOnboarding());
  await bridge.queueFlush();
  const mine = await readSnapshot();
  assert.ok(mine.anchorsToday.length);

  store.dispatch(startOver());
  await recordCheckin("green", "2026-12-23T08:00:00.000Z");
  await bridge.queueFlush();
  await bridge.consumeCheckins();
  assert.deepEqual(await readSnapshot(), mine, "it keeps what it shows");
  assert.deepEqual(store.getState().home.checkins, []);
  store.dispatch(allHere());
  await bridge.consumeCheckins();
  assert.equal(store.getState().home.checkins.length, 1, "the tap was only waiting");
});
