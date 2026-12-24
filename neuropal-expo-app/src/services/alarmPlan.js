// Which alarms this phone should have set right now, worked out from what the
// person has: anchors, reminders and the running focus block. Pure, so the tests
// can ask for any moment; services/alarms.js makes the phone match it.
//
// Every alarm has a name of its own ("np.anchor.a-1"), so setting it again
// replaces it, and anything else this app ever scheduled can be told apart and
// cancelled.
//
// The names of medicines never go into an alarm: it shows on a locked phone,
// and Android's own setting for that only hides it when the person asks it to.
import { clock } from "../utils/time";

const MEDICINE = /\bmed(?:s|ication|icine)?\b|\bpills?\b|\bdos(?:e|es|age)\b|\btablets?\b|\bfarmac\w*|\bmedicin\w*/i;
export const isMedicine = (item) => item?.category === "medication" || item?.icon === "medication" || MEDICINE.test(`${item?.title || ""} ${item?.subtitle || ""}`);

function anchorAlarms(a, now) {
  const { hour, minute } = a.time;
  const medicine = isMedicine(a);
  const base = {
    channel: medicine ? "medication" : "anchor",
    title: medicine ? "Medication" : a.title,
    body: medicine ? `It’s ${clock(a.time)}. Open NeuroPal to tick it off.` : a.subtitle || clock(a.time),
  };
  const today = new Date(now);
  today.setHours(hour, minute, 0, 0);
  if (a.status !== "done" || today <= now) {
    return [{ ...base, id: `np.anchor.${a.id}`, trigger: { type: "daily", hour, minute } }];
  }
  // Ticked before its time: it stays quiet today and rings on every other day.
  // One daily alarm can't skip a day, so the other six weekdays ring weekly and
  // this one on the next four dates (each start of the app sets them afresh).
  const weekday = today.getDay();
  const out = [];
  for (let d = 0; d < 7; d += 1) {
    if (d !== weekday) out.push({ ...base, id: `np.anchor.${a.id}.w${d}`, trigger: { type: "weekly", weekday: d + 1, hour, minute } });
  }
  for (let w = 1; w <= 4; w += 1) {
    const at = new Date(today);
    at.setDate(at.getDate() + 7 * w);
    out.push({ ...base, id: `np.anchor.${a.id}.n${w}`, trigger: { type: "date", date: at.getTime() } });
  }
  return out;
}

function reminderAlarm(r) {
  const medicine = isMedicine(r);
  return {
    id: `np.reminder.${r.id}`,
    channel: medicine ? "medication" : "reminder",
    title: medicine ? "Medication" : r.title,
    body: medicine ? `It’s ${clock(r.at)}. Open NeuroPal to tick it off.` : "Reminder",
    trigger: { type: "date", date: r.at },
  };
}

function focusAlarm(focus, sit, palName) {
  const base = { id: "np.focus", channel: "focus", trigger: { type: "date", date: focus.endsAt } };
  if (sit && !sit.endedAt && sit.endsAt === focus.endsAt) return { ...base, title: `${palName}: nice.`, body: `That’s your ${sit.minutes} minutes. Want to note what you did?` };
  if (focus.phase === "break") return { ...base, title: "Break’s over", body: "The next block is ready when you are." };
  return { ...base, title: "Focus time is up", body: `Take ${focus.breakMin} minutes.` };
}

const fingerprint = (alarm) => {
  const text = JSON.stringify([alarm.channel, alarm.title, alarm.body, alarm.trigger]);
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i += 1) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193) >>> 0;
  return h.toString(36);
};

export function planAlarms({ anchors = [], reminders = [], focus = null, sit = null, palName = "Pal", now = new Date() }) {
  const alarms = [
    ...anchors.filter((a) => a && a.time).flatMap((a) => anchorAlarms(a, now)),
    ...reminders.filter((r) => r && !r.done && r.at > now.getTime()).map(reminderAlarm),
    ...(focus && focus.running && focus.endsAt > now.getTime() ? [focusAlarm(focus, sit, palName)] : []),
  ];
  return alarms.map((a) => ({ ...a, mark: fingerprint(a) }));
}
