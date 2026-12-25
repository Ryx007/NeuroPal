// Times and dates the way this phone writes them ("08:15" or "8:15 am").
import { phoneClock } from "../services/phoneClock.js";

const two = (n) => String(n).padStart(2, "0");

/** A time of day: { hour, minute }, a Date, or milliseconds. */
export function clock(time) {
  const d = time && typeof time === "object" && !(time instanceof Date) ? new Date(2020, 0, 1, time.hour, time.minute) : new Date(time);
  // Its own setting where it can be asked, else what its language goes by.
  const all24 = phoneClock()?.uses24Hours();
  if (all24) return `${two(d.getHours())}:${two(d.getMinutes())}`;
  return d.toLocaleTimeString([], { hour: "numeric", minute: "2-digit", ...(all24 === false ? { hour12: true } : {}) });
}

/** "2 h 10 min", "35 min". */
export function span(minutes) {
  const m = Math.max(0, Math.round(minutes));
  const h = Math.floor(m / 60);
  if (!h) return `${m} min`;
  return m % 60 ? `${h} h ${m % 60} min` : `${h} h`;
}

const startOfDay = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();

/** "14:20", "yesterday 14:20", "Tue 14:20", "3 Mar". */
export function when(at, now = new Date()) {
  const d = new Date(at);
  const days = Math.round((startOfDay(now) - startOfDay(d)) / 86400000);
  if (days === 0) return clock(d);
  if (days === 1) return `yesterday ${clock(d)}`;
  if (days === -1) return `tomorrow ${clock(d)}`;
  if (Math.abs(days) < 7) return `${d.toLocaleDateString([], { weekday: "short" })} ${clock(d)}`;
  return d.toLocaleDateString([], { day: "numeric", month: "short", ...(d.getFullYear() !== now.getFullYear() ? { year: "numeric" } : {}) });
}
