// What Home says about the day, worked out for one moment. Pure; the screens ask
// again every minute (hooks/useMinute.js).
import { span } from "../utils/time";
import { localDate } from "./dayModel";

/** An anchor is "now" for this many minutes after its time. */
export const NOW_MIN = 15;

const minuteOfDay = (d) => d.getHours() * 60 + d.getMinutes();
export const minutesTo = (anchor, now) => anchor.time.hour * 60 + anchor.time.minute - minuteOfDay(now);

/**
 * → { anchor, minutes, missed }: the anchor that is now or comes next (null when
 * none is left today) and the ones that passed without a tick, latest first.
 */
export function anchorsToday(anchors, now = new Date()) {
  const open = (Array.isArray(anchors) ? anchors : [])
    .filter((a) => a && a.time && a.status !== "done")
    .map((anchor) => ({ anchor, minutes: minutesTo(anchor, now) }))
    .sort((a, b) => a.minutes - b.minutes);
  const next = open.find((x) => x.minutes > -NOW_MIN) || null;
  const missed = open.filter((x) => x.minutes <= -NOW_MIN).reverse();
  return { anchor: next?.anchor || null, minutes: next?.minutes ?? null, missed };
}

/** "now", "in 35 min", "in 2 h 10 min", "2 h ago". */
export function whenAnchor(minutes) {
  if (minutes > 0) return `in ${span(minutes)}`;
  return minutes > -NOW_MIN ? "now" : `${span(-minutes)} ago`;
}

/**
 * Today's check-in: { state, since } where `since` is when this state began, or
 * null when there was none today (yesterday's says nothing about now).
 */
export function checkinToday(checkins, now = new Date()) {
  const today = localDate(now);
  const list = (Array.isArray(checkins) ? checkins : []).filter((c) => localDate(new Date(c.at)) === today);
  const last = list.at(-1);
  if (!last) return null;
  let i = list.length - 1;
  while (i > 0 && list[i - 1].state === last.state) i -= 1;
  return { state: last.state, level: last.level, since: list[i].at };
}

export function greeting(now = new Date()) {
  const h = now.getHours();
  if (h < 5) return "Good night";
  if (h < 12) return "Good morning";
  if (h < 18) return "Good afternoon";
  return "Good evening";
}
