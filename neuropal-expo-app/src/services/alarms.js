import { AppState, Linking, Platform } from "react-native";

import { planAlarms } from "./alarmPlan";

// Keeps the phone's alarms in step with the anchors, the reminders and the focus
// timer. Screens never set or cancel an alarm: they change the store, and this
// makes the phone match the plan (alarmPlan.js). At every start all of it is set
// again, because a phone forgets alarms when an app is stopped by force, and
// whatever an older version left behind is cancelled.
//
// Permission is asked for when something that rings is first made
// (askForAlarms), never at start. A browser can't set alarms: there the pop-up in
// the open app is all there is.

const CHANNELS = {
  medication: { name: "Medication", importance: "MAX", vibrationPattern: [0, 400, 200, 400, 200, 400] },
  anchor: { name: "Anchors", importance: "HIGH", vibrationPattern: [0, 250, 250, 250] },
  reminder: { name: "Reminders", importance: "HIGH", vibrationPattern: [0, 250, 250, 250] },
  focus: { name: "Focus timer", importance: "DEFAULT", vibrationPattern: [0, 150] },
};
// Android takes a channel's settings only once, so these have new names; the old
// ones (without the lock-screen setting) go.
const OLD_CHANNELS = ["medication", "anchor", "reminder", "pomodoro"];
const channelId = (channel) => `np-${channel}`;

let N = null;
function notifications() {
  if (Platform.OS === "web") return null;
  if (!N) {
    N = require("expo-notifications");
    N.setNotificationHandler({
      handleNotification: async () => ({ shouldShowBanner: true, shouldShowList: true, shouldPlaySound: true, shouldSetBadge: false }),
    });
  }
  return N;
}

// modules/np-alarms: may this app ring to the minute? (Android 12 and later ask.)
let exactModule;
function exactAlarms() {
  if (Platform.OS !== "android") return null;
  if (exactModule === undefined) {
    try {
      exactModule = require("expo").requireOptionalNativeModule("NpAlarms");
    } catch {
      exactModule = null;
    }
  }
  return exactModule;
}

let channelsMade = null;
function makeChannels(api) {
  if (Platform.OS !== "android") return Promise.resolve();
  channelsMade ??= (async () => {
    for (const id of OLD_CHANNELS) await api.deleteNotificationChannelAsync(id).catch(() => {});
    for (const [id, c] of Object.entries(CHANNELS)) {
      await api.setNotificationChannelAsync(channelId(id), {
        name: c.name,
        importance: api.AndroidImportance[c.importance],
        vibrationPattern: c.vibrationPattern,
        sound: "default",
        lockscreenVisibility: api.AndroidNotificationVisibility.PRIVATE,
      });
    }
  })().catch(() => {
    channelsMade = null;
  });
  return channelsMade;
}

// ---- can they ring? ----------------------------------------------------------
// ring:  "on" | "ask" (never asked) | "off" (refused) | "none" (a browser)
// exact: true | false (Android may be up to an hour late) | null (not a question here)
let status = { ring: Platform.OS === "web" ? "none" : "ask", exact: null };
const listeners = new Set();
export const getAlarmStatus = () => status;
export function subscribeAlarms(fn) {
  listeners.add(fn);
  return () => listeners.delete(fn);
}
function report(next) {
  if (next.ring === status.ring && next.exact === status.exact) return;
  status = next;
  listeners.forEach((fn) => fn());
}
const ringOf = (p) => (p.granted ? "on" : p.canAskAgain === false ? "off" : "ask");

async function look() {
  const api = notifications();
  if (!api) return;
  let exact = null;
  try {
    const module = exactAlarms();
    if (module) exact = Boolean(module.allowed());
  } catch {
    // an older Android, or a build without the module: nothing to say
  }
  try {
    report({ ring: ringOf(await api.getPermissionsAsync()), exact });
  } catch {
    // keep what we knew
  }
}

/** Something that rings was made. Asks once; true when alarms can ring. */
export async function askForAlarms() {
  const api = notifications();
  if (!api) return false;
  await look();
  if (status.ring === "ask") {
    try {
      report({ ...status, ring: ringOf(await api.requestPermissionsAsync()) });
    } catch {
      // the question couldn't be shown
    }
  }
  return status.ring === "on";
}

/** "Turn on": the question if Android still allows it, else its settings page. */
export async function turnOnAlarms() {
  if (status.ring === "ask") await askForAlarms();
  else await openNotificationSettings();
}

async function openNotificationSettings() {
  if (Platform.OS === "android" && Linking.sendIntent) {
    try {
      await Linking.sendIntent("android.settings.APP_NOTIFICATION_SETTINGS", [{ key: "android.provider.extra.APP_PACKAGE", value: "io.neuropal.app" }]);
      return;
    } catch {
      // fall back to the app's own page in the settings
    }
  }
  await Linking.openSettings().catch(() => {});
}

export function allowExactAlarms() {
  try {
    exactAlarms()?.openSettings();
  } catch {
    Linking.openSettings().catch(() => {});
  }
}

// ---- matching the phone to the plan --------------------------------------------

function toTrigger(api, { type, ...rest }, channel) {
  return { type: api.SchedulableTriggerInputTypes[type.toUpperCase()], ...rest, channelId: channelId(channel) };
}

async function match(plan, fresh) {
  const api = notifications();
  if (!api) return;
  await makeChannels(api);
  const wanted = new Map(plan.map((a) => [a.id, a]));
  const set = new Map();
  for (const s of await api.getAllScheduledNotificationsAsync()) {
    if (wanted.has(s.identifier)) set.set(s.identifier, s.content?.data?.mark);
    else await api.cancelScheduledNotificationAsync(s.identifier).catch(() => {});
  }
  for (const a of plan) {
    if (!fresh && set.get(a.id) === a.mark) continue;
    await api
      .scheduleNotificationAsync({
        identifier: a.id,
        content: { title: a.title, body: a.body, sound: true, data: { mark: a.mark } },
        trigger: toTrigger(api, a.trigger, a.channel),
      })
      .catch(() => {});
  }
}

/** Now, once: a place-based anchor whose place was reached. */
export async function ringNow({ id, title, body, channel = "anchor" }) {
  const api = notifications();
  if (!api) return;
  await makeChannels(api);
  await api
    .scheduleNotificationAsync({ identifier: id, content: { title, body, sound: true }, trigger: Platform.OS === "android" ? { channelId: channelId(channel) } : null })
    .catch(() => {});
}

export function startAlarms(store) {
  if (!notifications()) return () => {};
  const parts = ({ opening, onboarding, home, reminders, focus, pal, look: l }) => [opening, onboarding.completed, home.anchors, home.dayStamp, reminders.items, focus.running, focus.endsAt, focus.phase, pal.sit, l.pal.name];
  let seen = parts(store.getState());
  let running = false;
  let again = null; // { fresh }

  // One pass at a time; whatever changed meanwhile gets a pass of its own.
  const run = async (fresh) => {
    if (running) {
      again = { fresh: fresh || Boolean(again?.fresh) };
      return;
    }
    const { opening, onboarding, home, reminders, focus, pal, look: l } = store.getState();
    if (opening) return; // someone else's things are being read
    running = true;
    // The anchors a new phone starts with are examples until the first steps are done.
    const anchors = onboarding.completed ? home.anchors : [];
    try {
      await match(planAlarms({ anchors, reminders: reminders.items, focus, sit: pal.sit, palName: l.pal.name }), fresh);
    } catch {
      // the next change or the next start tries again
    }
    running = false;
    if (again) {
      const next = again;
      again = null;
      run(next.fresh);
    }
  };

  look().then(() => run(true));
  const offStore = store.subscribe(() => {
    const next = parts(store.getState());
    if (next.every((x, i) => x === seen[i])) return;
    seen = next;
    run(false);
  });
  const app = AppState.addEventListener("change", async (next) => {
    if (next !== "active") return;
    const before = status;
    await look();
    // Allowed in Android's settings meanwhile: set them again, now to the minute.
    if (status !== before) run(true);
  });
  return () => {
    offStore();
    app.remove();
  };
}
