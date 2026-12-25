import { useSyncExternalStore } from "react";

// The calming steps open over anything: any screen, any sheet, the sign-in, the
// start of the app. So they are not a route but one window of their own
// (CalmHost, mounted next to the whole app), opened from here.
//
//   openCalm()          the steps
//   openCalm("people")  the people to call

let state = { open: false, page: "steps" };
const listeners = new Set();
const set = (next) => {
  state = next;
  listeners.forEach((fn) => fn());
};

export function openCalm(page) {
  set({ open: true, page: page === "people" ? "people" : "steps" });
}
export function closeCalm() {
  set({ ...state, open: false });
}
const subscribe = (fn) => {
  listeners.add(fn);
  return () => listeners.delete(fn);
};
const get = () => state;
export const useCalm = () => useSyncExternalStore(subscribe, get, get);
