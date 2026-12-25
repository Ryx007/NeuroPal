// Things that count for today: the focus timer, check-ins tapped on the widget,
// the next anchor.
import assert from "node:assert/strict";
import { test } from "node:test";

import { configureStore } from "@reduxjs/toolkit";

import { AsyncStorage, kv, notifyState, phoneSays, settle } from "./stubs.mjs";

const { rootReducer } = await import("../src/store/reducer.js");
const F = await import("../src/store/slices/focusSlice.js");
const { startFocusClock } = await import("../src/services/focusClock.js");
const { createWidgetBridge } = await import("../src/widgets/bridge.js");
const { readSnapshot, recordCheckin } = await import("../src/widgets/storage.js");
const { createPersistence } = await import("../src/store/persist.js");
const { fileStore } = await import("../src/services/fileStore.js");
const { completeOnboarding } = await import("../src/store/slices/onboardingSlice.js");
const { allHere, startOver } = await import("../src/store/reducer.js");
const { resolveClassicPalette } = await import("../src/theme/tokens/index.js");

const { unfinishedReading } = await import("../src/services/palAssistant.js");
const { clock, when } = await import("../src/utils/time.js");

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
  const bridge = createWidgetBridge({ store, getPalette: () => ({}), save: async () => {} });
  await bridge.consumeCheckins().catch(() => {});
  await settle();
  const { checkins, nervousState } = store.getState().home;
  assert.deepEqual(checkins.map((c) => [c.state, c.at.slice(11, 16)]), [["green", "08:00"], ["yellow", "12:00"], ["green", "17:00"]]);
  assert.equal(nervousState, "green");
  assert.equal(await AsyncStorage.getItem("neuropal-widget-checkins"), null);
});

test("a check-in from the widget is written down at once: in the background the app may be gone before any timer runs", async (t) => {
  kv.clear();
  const store = newStore();
  const phone = createPersistence({ store, kv: AsyncStorage, files: fileStore });
  await phone.load();
  await recordCheckin("yellow", "2026-12-23T12:00:00.000Z");
  t.mock.timers.enable({ apis: ["setTimeout"] }); // none of them runs
  await createWidgetBridge({ store, getPalette: () => ({}), save: phone.flush }).consumeCheckins();
  t.mock.timers.reset();
  phone.stop();
  const next = newStore();
  await createPersistence({ store: next, kv: AsyncStorage, files: fileStore }).load();
  assert.deepEqual(next.getState().home.checkins.map((c) => c.state), ["yellow"]);
  assert.equal(next.getState().home.nervousState, "yellow");
});

test("the widget: no example anchors before the first steps, nothing while someone else's things are read", async () => {
  kv.clear();
  const store = newStore();
  const bridge = createWidgetBridge({ store, getPalette: () => resolveClassicPalette({ theme: "dark", accent: "ruby" }), save: async () => {} });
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

test("times are written the way the phone is set, whatever its language", () => {
  const now = new Date(2026, 11, 24, 21, 0);
  assert.equal(clock({ hour: 14, minute: 5 }), "14:05");
  assert.equal(when(new Date(2026, 11, 23, 8, 15), now), "yesterday 08:15");
  phoneSays.hours24 = false;
  assert.match(clock({ hour: 14, minute: 5 }), /^2:05.pm$/i);
  phoneSays.hours24 = true;
});

test("reading to go on with: what was read last, not what is finished or still being prepared", () => {
  const docs = [
    { id: "old", readingProgress: 0.5, lastReadAt: "2026-12-01T10:00:00Z" },
    { id: "last", readingProgress: 0.2, lastReadAt: "2026-12-23T10:00:00Z" },
    { id: "done", readingProgress: 0.998, lastReadAt: "2026-12-24T10:00:00Z" },
    { id: "new", readingProgress: 0, progress: 0.4, status: "chunking" },
  ];
  assert.equal(unfinishedReading(docs).id, "last");
  assert.equal(unfinishedReading(docs.slice(2)), null);
});
