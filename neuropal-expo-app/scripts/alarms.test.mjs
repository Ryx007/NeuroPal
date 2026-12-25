// The phone's alarms (src/services/alarms.js, alarmPlan.js) against a stand-in
// for Android's schedule, with the real store.
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";

import { configureStore } from "@reduxjs/toolkit";

import { Notifications, alarmsSet, notifyState, phoneSays, settle } from "./stubs.mjs";

const alarms = await import("../src/services/alarms.js");
const { planAlarms } = await import("../src/services/alarmPlan.js");
const { allHere, rootReducer, startOver } = await import("../src/store/reducer.js");
const H = await import("../src/store/slices/homeSlice.js");
const R = await import("../src/store/slices/remindersSlice.js");
const F = await import("../src/store/slices/focusSlice.js");
const { completeOnboarding } = await import("../src/store/slices/onboardingSlice.js");

beforeEach(() => {
  alarmsSet.clear();
  Object.assign(notifyState, { granted: true, canAskAgain: true, asked: 0, answer: true });
});
const freshStore = () => configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
const newStore = () => {
  const store = freshStore();
  store.dispatch(completeOnboarding());
  return store;
};
const list = () =>
  [...alarmsSet.values()].map(({ content, trigger: t }) => `${t.type} ${t.hour !== undefined ? `${t.hour}:${String(t.minute).padStart(2, "0")}` : new Date(t.date).toISOString()} ${content.title}`);
const day = (h, m = 0) => new Date(2026, 11, 24, h, m); // a Thursday

test("the leftovers of older versions go, and ten starts later there is still one alarm per anchor", async () => {
  for (let i = 0; i < 6; i += 1) await Notifications.scheduleNotificationAsync({ content: { title: "Morning meds", data: { kind: "medication", refId: "a-1" } }, trigger: { type: "daily", hour: 8, minute: 15, channelId: "medication" } });
  await Notifications.scheduleNotificationAsync({ content: { title: "gone reminder", data: { kind: "reminder", refId: "r-x" } }, trigger: { type: "date", date: Date.now() + 1e6 } });
  notifyState.channels.set("medication", {});
  const store = newStore();
  for (let i = 0; i < 10; i += 1) {
    const stop = alarms.startAlarms(store);
    await settle();
    stop();
  }
  const anchors = store.getState().home.anchors;
  assert.deepEqual([...alarmsSet.keys()].sort(), anchors.map((a) => `np.anchor.${a.id}`).sort());
  assert.equal(notifyState.channels.has("medication"), false);
  assert.equal(notifyState.channels.get("np-medication").lockscreenVisibility, Notifications.AndroidNotificationVisibility.PRIVATE);
});

test("moving the meds moves the alarm; deleting the anchor ends it", async () => {
  const store = newStore();
  const stop = alarms.startAlarms(store);
  await settle();
  store.dispatch(H.updateAnchor({ id: "a-1", hour: 9, minute: 0 }));
  await settle();
  assert.deepEqual(list().filter((x) => /Medication/.test(x)), ["daily 9:00 Medication"]);
  store.dispatch(H.removeAnchor("a-1"));
  await settle();
  assert.deepEqual(list().filter((x) => /Medication/.test(x)), []);
  stop();
});

test("a reminder: ticked it is silent, unticked it rings, snoozed it rings again in ten minutes", async () => {
  const store = newStore();
  const stop = alarms.startAlarms(store);
  await settle();
  const at = Date.now() + 3600e3;
  store.dispatch(R.addReminder({ id: "r-1", title: "Call the lab", at, done: false }));
  await settle();
  assert.equal(alarmsSet.get("np.reminder.r-1").trigger.date, at);
  store.dispatch(R.toggleReminderDone("r-1"));
  await settle();
  assert.equal(alarmsSet.has("np.reminder.r-1"), false);
  store.dispatch(R.toggleReminderDone("r-1"));
  await settle();
  assert.equal(alarmsSet.has("np.reminder.r-1"), true);
  const before = Date.now();
  store.dispatch(R.snoozeReminder({ id: "r-1", minutes: 10 }));
  await settle();
  const next = alarmsSet.get("np.reminder.r-1").trigger.date;
  assert.ok(next >= before + 600e3 && next < before + 610e3);
  store.dispatch(R.removeReminder("r-1"));
  await settle();
  assert.equal(alarmsSet.has("np.reminder.r-1"), false);
  stop();
});

test("the focus block: one alarm, gone when it is paused", async () => {
  const store = newStore();
  const stop = alarms.startAlarms(store);
  await settle();
  const endsAt = Date.now() + 25 * 60e3;
  store.dispatch(F.startPhase({ endsAt }));
  await settle();
  assert.equal(alarmsSet.get("np.focus").trigger.date, endsAt);
  store.dispatch(F.pausePhase());
  await settle();
  assert.equal(alarmsSet.has("np.focus"), false);
  stop();
});

test("an anchor ticked before its time stays quiet today and rings every other day", () => {
  const anchor = { id: "a", title: "Lunch", time: { hour: 13, minute: 0 }, status: "done" };
  const early = planAlarms({ anchors: [anchor], now: day(11) });
  const weekly = early.filter((a) => a.trigger.type === "weekly").map((a) => a.trigger.weekday).sort();
  assert.deepEqual(weekly, [1, 2, 3, 4, 6, 7], "every weekday but this Thursday (5)");
  const dates = early.filter((a) => a.trigger.type === "date").map((a) => new Date(a.trigger.date));
  assert.deepEqual(dates.map((d) => [d.getMonth(), d.getDate(), d.getHours()]), [[11, 31, 13], [0, 7, 13], [0, 14, 13], [0, 21, 13]]);
  // after its time, or not ticked: the plain daily alarm
  for (const plan of [planAlarms({ anchors: [anchor], now: day(14) }), planAlarms({ anchors: [{ ...anchor, status: "upcoming" }], now: day(11) })]) {
    assert.deepEqual(plan.map((a) => a.trigger), [{ type: "daily", hour: 13, minute: 0 }]);
  }
});

test("a medicine's name never goes into an alarm", () => {
  const plan = planAlarms({
    anchors: [{ id: "a", title: "Lamotrigine 100 mg", subtitle: "one pill", time: { hour: 8, minute: 15 }, status: "upcoming" }],
    reminders: [{ id: "r", title: "Quetiapine", category: "medication", at: day(20).getTime(), done: false }],
    now: day(7),
  });
  assert.equal(plan.length, 2);
  assert.doesNotMatch(JSON.stringify(plan), /lamotrigine|quetiapine|100 mg|pill/i);
  assert.ok(plan.every((a) => a.channel === "medication" && a.title === "Medication"));
});

test("permission: never asked at the start, once when something that rings is made", async () => {
  Object.assign(notifyState, { granted: false, answer: false });
  const store = newStore();
  const stop = alarms.startAlarms(store);
  await settle();
  assert.equal(notifyState.asked, 0);
  assert.equal(alarms.getAlarmStatus().ring, "ask");
  assert.equal(await alarms.askForAlarms(), false);
  assert.equal(await alarms.askForAlarms(), false);
  assert.equal(notifyState.asked, 1);
  assert.equal(alarms.getAlarmStatus().ring, "off", "the anchor list can say so");
  stop();
});

test("the example anchors of a new phone don't ring until the first steps are done, nor after an account is gone", async () => {
  const store = freshStore();
  const stop = alarms.startAlarms(store);
  await settle();
  assert.equal(alarmsSet.size, 0);
  store.dispatch(completeOnboarding());
  await settle();
  assert.equal(alarmsSet.size, store.getState().home.anchors.length);

  store.dispatch(startOver()); // someone else's things are being read
  await settle();
  assert.ok(alarmsSet.size, "nothing is touched before they are there");
  store.dispatch(allHere());
  await settle();
  assert.equal(alarmsSet.size, 0);
  stop();
});

test("in another time zone the app starts again once it is in front, not while it reads aloud", async () => {
  const { startZoneWatch } = await import("../src/services/timeZone.js");
  const { AppState } = await import("react-native");
  phoneSays.at = "Europe/Rome";
  const stop = startZoneWatch();
  AppState.emit("background");
  AppState.emit("active");
  await settle();
  assert.equal(phoneSays.restarts, 0);
  AppState.emit("background");
  phoneSays.at = "Asia/Kolkata";
  await settle();
  assert.equal(phoneSays.restarts, 0, "nobody is looking: the alarms are Android's own business then");
  AppState.emit("active");
  await settle();
  assert.equal(phoneSays.restarts, 1);
  stop();
  phoneSays.at = "Europe/Rome";
});
