import { AppState } from "react-native";

import Toast from "../components/toast";
import { phaseCompleted } from "../store/slices/focusSlice";
import { getAlarmStatus } from "./alarms";

// Ends a focus block or a break when its time is up, whatever screen is open.
// Its alarm rings on its own (services/alarms.js); where alarms can't ring, the
// open app says it.
export function startFocusClock(store) {
  let timer = null;
  let armedFor = null;

  const check = () => {
    clearTimeout(timer);
    const { focus, pal } = store.getState();
    armedFor = focus.running ? focus.endsAt : null;
    if (!armedFor) return;
    const left = armedFor - Date.now();
    if (left > 0) {
      timer = setTimeout(check, Math.min(left, 2 ** 31 - 1));
      return;
    }
    const sitting = pal.sit && pal.sit.endsAt === focus.endsAt; // Pal says it then
    store.dispatch(phaseCompleted());
    if (sitting || getAlarmStatus().ring === "on") return;
    if (focus.phase === "work") Toast.show({ type: "success", text1: "Focus time is up", text2: `Take ${focus.breakMin} minutes.` });
    else Toast.show({ type: "success", text1: "Break’s over", text2: "The next block is ready when you are." });
  };

  const unsubscribe = store.subscribe(() => {
    const { focus } = store.getState();
    if ((focus.running ? focus.endsAt : null) !== armedFor) check();
  });
  const app = AppState.addEventListener("change", (next) => {
    if (next === "active") check();
  });
  check();
  return () => {
    clearTimeout(timer);
    unsubscribe();
    app.remove();
  };
}
