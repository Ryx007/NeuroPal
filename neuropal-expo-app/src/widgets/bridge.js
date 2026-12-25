// The non-React half of the app-side widget bridge; useWidgetBridge.android.js
// wires it to the component lifecycle. Android only (imports render.js).

import { middleOfState } from "../components/home/stateScale";
import { recordCheckin, setNervousState } from "../store/slices/homeSlice";
import { buildSnapshot, snapshotKey } from "./model";
import { refreshPalWidgets } from "./render";
import { getLinkKey, readSnapshot, takeCheckins, writeSnapshot } from "./storage";

// Flushes run one at a time (module-wide, even across remounts) and read the
// store when they start, so the last one to finish wrote the latest state.
let flushChain = Promise.resolve();

/**
 * @param {object} p
 *   store       the Redux store (getState / dispatch)
 *   getPalette  () => the resolved palette (ThemeProvider), read at flush time
 *   save        () => what the store holds goes to the phone now (store/phone.js)
 */
export function createWidgetBridge({ store, getPalette, save }) {
  let hint = null; // last widget check-in applied: {state, at}
  let lastKey = ""; // last snapshot written (minus updatedAt)

  async function flush({ forceRefresh = false } = {}) {
    const { home: all, look, onboarding, opening } = store.getState();
    if (opening) return; // someone else's things are being read
    // The anchors a new phone starts with are examples until the first steps are done.
    const home = onboarding.completed ? all : { ...all, anchors: [] };
    const now = new Date();
    const state = home.nervousState;
    let stateAt = null;
    if (state) {
      if (hint && hint.state === state) {
        stateAt = hint.at; // applied from a widget check-in: keep its time
      } else {
        hint = null;
        const prev = await readSnapshot();
        stateAt = prev && prev.state === state && prev.stateAt ? prev.stateAt : now.toISOString();
      }
    }
    const linkKey = await getLinkKey().catch(() => null);
    const snapshot = buildSnapshot({ home, look, palette: getPalette(), stateAt, now, linkKey });
    const key = snapshotKey(snapshot);
    if (key === lastKey) {
      if (forceRefresh) await refreshPalWidgets();
      return;
    }
    await writeSnapshot(snapshot);
    lastKey = key;
    await refreshPalWidgets({ snapshot });
  }

  // Write the snapshot (if anything changed) and redraw the widgets.
  function queueFlush(options) {
    flushChain = flushChain
      .then(() => flush(options))
      .catch((e) => {
        // Widget missing from this build, storage full… the app carries on.
        if (typeof __DEV__ !== "undefined" && __DEV__) console.warn("[widget] snapshot not written:", e?.message || e);
      });
    return flushChain;
  }

  // Check-ins tapped on the widget while the app was closed: all of them join
  // the history, each at the time it was tapped. The newest becomes the state,
  // unless the app has a newer check-in of its own.
  async function consumeCheckins() {
    if (store.getState().opening) return; // they wait for the next time
    const taps = [...(await takeCheckins())].sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
    const latest = taps.at(-1);
    if (!latest) return;
    const history = store.getState().home.checkins || [];
    const last = history.length ? Date.parse(history[history.length - 1].at) : NaN;
    const newer = !Number.isFinite(last) || Date.parse(latest.at) > last;
    for (const tap of taps) store.dispatch(recordCheckin({ state: tap.state, level: middleOfState(tap.state), at: tap.at }));
    if (newer) {
      hint = latest;
      store.dispatch(setNervousState(latest.state));
    }
    // The widget's list is gone, so this is the only copy, and in the background
    // the app can be stopped at any moment and no timer runs.
    await save();
    // Until the snapshot carries the new state the widget would show the old one.
    if (newer) await queueFlush();
  }

  return { queueFlush, consumeCheckins };
}
