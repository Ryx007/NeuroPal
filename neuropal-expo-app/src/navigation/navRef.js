import { createNavigationContainerRef } from "@react-navigation/native";

// Navigation from outside the screens (the bar, a link from the home-screen
// widget). Before the navigator exists, the last wish waits for it.
export const navRef = createNavigationContainerRef();

let waiting = null;

export function goTo(name, params) {
  if (navRef.isReady()) navRef.navigate(name, params);
  else waiting = { name, params };
}

export function goWaiting() {
  if (!waiting || !navRef.isReady()) return;
  const { name, params } = waiting;
  waiting = null;
  if (navRef.getRootState()?.routeNames?.includes(name)) navRef.navigate(name, params);
}
