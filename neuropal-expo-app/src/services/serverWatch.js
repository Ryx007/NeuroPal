// A server that can't be reached is asked again by itself: soon at first, then
// twice a minute, and at once when the app comes back to the front. What waited
// for it (places, bookmarks, notes, the day) goes out when it answers: they
// listen to subscribeApi.
import { AppState } from "react-native";

import { getApiStatus, recheckApi, subscribeApi } from "../store/ApiLink";

const FIRST_MS = 5000;
const MOST_MS = 30000;

export function startServerWatch() {
  let timer = null;
  let wait = FIRST_MS;
  const ask = () => {
    if (AppState.currentState !== "active") return; // it comes back to the front first
    wait = Math.min(MOST_MS, wait * 2);
    recheckApi();
  };
  const plan = ({ state, checking }) => {
    clearTimeout(timer);
    if (state !== "down") wait = FIRST_MS;
    else if (!checking) timer = setTimeout(ask, wait);
  };
  const off = subscribeApi(plan);
  const sub = AppState.addEventListener("change", () => {
    if (getApiStatus().state !== "down") return;
    wait = FIRST_MS;
    ask();
  });
  plan(getApiStatus());
  return () => {
    clearTimeout(timer);
    off();
    sub.remove();
  };
}
