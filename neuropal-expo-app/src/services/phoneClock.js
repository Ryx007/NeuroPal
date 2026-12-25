// modules/np-alarms: what only Android itself can say about its clock (may this app
// ring to the minute, 12 or 24 hours). null in a browser and in Expo Go.
let found;

export function phoneClock() {
  if (found === undefined) {
    try {
      found = require("expo").requireOptionalNativeModule("NpAlarms");
    } catch {
      found = null;
    }
  }
  return found;
}
