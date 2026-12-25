import { Platform } from "react-native";

// Puts a reminder or an anchor into the phone's own calendar, whichever one it
// syncs, also without a connection. A browser has none: there the caller offers
// a link to Google Calendar.

export async function addToDeviceCalendar({ title, startMs, durationMin = 15, notes }) {
  if (Platform.OS === "web") {
    throw new Error("A browser can’t reach your phone’s calendar.");
  }
  const Calendar = require("expo-calendar");
  const perm = await Calendar.requestCalendarPermissionsAsync();
  if (!perm.granted) {
    throw new Error("NeuroPal may not use your calendar. You can allow it in Android’s settings.");
  }
  let calendarId = null;
  if (Platform.OS === "ios") {
    const def = await Calendar.getDefaultCalendarAsync();
    calendarId = def?.id;
  } else {
    const cals = await Calendar.getCalendarsAsync(Calendar.EntityTypes.EVENT);
    const writable = cals.filter((c) => c.allowsModifications);
    // prefer the primary Google account calendar when present
    calendarId = (writable.find((c) => c.isPrimary) || writable[0])?.id;
  }
  if (!calendarId) throw new Error("This phone has no calendar to write to.");
  return Calendar.createEventAsync(calendarId, {
    title,
    startDate: new Date(startMs),
    endDate: new Date(startMs + durationMin * 60000),
    notes: notes || "Set in NeuroPal",
  });
}
