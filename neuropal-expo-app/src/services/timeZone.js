// The phone is in another time zone than at the start of the app. The
// JavaScript engine keeps the offset it started with, and React Native 0.83
// doesn't tell it: "today", the greeting and what is next would go on in the
// old zone. So the app starts again, which takes a second and brings everything
// back from the phone's storage. Not while something is read aloud: then the
// next time the app comes to the front.
//
// The alarms don't wait for this: modules/np-alarms sets them right as soon as
// the zone changes, also while the app is closed (ClockReceiver).
import { AppState } from "react-native";

import { openNow } from "../reader/session";
import { phone } from "../store/phone";
import { phoneClock } from "./phoneClock";

function zone() {
  try {
    return phoneClock()?.zone?.() ?? null;
  } catch {
    return null; // a build without it
  }
}

export function startZoneWatch() {
  const from = zone();
  if (!from) return () => {};
  const sub = AppState.addEventListener("change", async (next) => {
    if (next !== "active" || openNow()?.state.voice.on) return;
    const now = zone();
    if (!now || now === from) return;
    await phone.flush();
    await require("expo").reloadAppAsync("another time zone");
  });
  return () => sub.remove();
}
