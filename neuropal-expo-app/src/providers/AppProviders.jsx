import AsyncStorage from "@react-native-async-storage/async-storage";
import { useEffect, useState } from "react";
import { AppState } from "react-native";
import { Provider } from "react-redux";

import { startSitClock } from "../components/pal/sitControl";
import Toast from "../components/toast";
import { startReading } from "../reader/start";
import { startAlarms } from "../services/alarms";
import { startAppearanceSync } from "../services/appearanceSync";
import { startDayClock, startDaySync } from "../services/daySync";
import { startFocusClock } from "../services/focusClock";
import { startNotesSync } from "../services/notesSync";
import { startServerWatch } from "../services/serverWatch";
import { startSession } from "../services/session";
import { startZoneWatch } from "../services/timeZone";
import { appStore } from "../store";
import { hasAnySession } from "../store/ApiLink";
import { phone } from "../store/phone";

const CRASH_KEY = "np.lastCrash";

// A fatal JavaScript error is written down before the app dies, so the next
// start can say what happened instead of looking like a silent restart.
if (typeof ErrorUtils !== "undefined" && ErrorUtils.getGlobalHandler) {
  const before = ErrorUtils.getGlobalHandler();
  ErrorUtils.setGlobalHandler((error, isFatal) => {
    if (isFatal) {
      phone.flush();
      AsyncStorage.setItem(CRASH_KEY, String(error?.message || error).slice(0, 300)).catch(() => {});
    }
    before?.(error, isFatal);
  });
}

async function reportLastCrash() {
  try {
    const said = await AsyncStorage.getItem(CRASH_KEY);
    if (!said) return;
    await AsyncStorage.removeItem(CRASH_KEY);
    console.warn("[crash] the app stopped last time:", said);
    Toast.show({ type: "error", text1: "NeuroPal stopped by itself last time", text2: "What you had saved is still here." });
  } catch {
    // best effort
  }
}

// Each of these works on the phone alone and never throws into the app.
function startServices() {
  for (const start of [startServerWatch, startDayClock, startFocusClock, startSitClock, startDaySync, startAppearanceSync, startNotesSync, startReading, startAlarms, startZoneWatch]) {
    try {
      start(appStore);
    } catch (error) {
      console.warn("[start]", error);
    }
  }
}

export function AppProviders({ children }) {
  const [ready, setReady] = useState(false);

  useEffect(() => {
    let alive = true;
    (async () => {
      await phone.load({ signedIn: await hasAnySession().catch(() => false) });
      if (!alive) return;
      setReady(true);
      startServices();
      startSession(appStore, phone);
      reportLastCrash();
    })();
    // Leaving the app: whatever still waits for its pause is written now.
    const sub = AppState.addEventListener("change", (next) => {
      if (next !== "active") phone.flush();
    });
    const onHide = () => phone.flush();
    if (typeof window !== "undefined" && typeof window.addEventListener === "function") window.addEventListener("pagehide", onHide);
    return () => {
      alive = false;
      sub.remove();
      if (typeof window !== "undefined" && typeof window.removeEventListener === "function") window.removeEventListener("pagehide", onHide);
    };
  }, []);

  if (!ready) return null;
  return <Provider store={appStore}>{children}</Provider>;
}
