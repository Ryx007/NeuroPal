import { useEffect, useState } from "react";
import { AppState } from "react-native";

/** The time, new at every full minute and whenever the app comes back. */
export function useMinute() {
  const [now, setNow] = useState(() => new Date());
  useEffect(() => {
    let timer = null;
    const tick = () => {
      const d = new Date();
      setNow(d);
      timer = setTimeout(tick, 60050 - (d.getTime() % 60000));
    };
    timer = setTimeout(tick, 60050 - (Date.now() % 60000));
    const sub = AppState.addEventListener("change", (next) => {
      if (next !== "active") return;
      clearTimeout(timer);
      tick();
    });
    return () => {
      clearTimeout(timer);
      sub.remove();
    };
  }, []);
  return now;
}
