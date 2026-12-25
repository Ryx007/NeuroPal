// The phone's own "new event" page, filled in: the person sees which calendar it
// goes to and saves it there, also without a connection. So NeuroPal never asks to
// read anyone's calendar. A browser has no such page: there the caller offers a
// link to Google Calendar.
export async function addToDeviceCalendar({ title, startMs, durationMin = 15 }) {
  const { createEventInCalendarAsync } = require("expo-calendar");
  await createEventInCalendarAsync({ title, startDate: new Date(startMs), endDate: new Date(startMs + durationMin * 60000), notes: "From NeuroPal" });
}
