// Shared bits for anchors: the kind's icon and plain words for "when".
import { hhmm, minutesOfDay, type Anchor, type AnchorCategory } from "@/lib/neuropal/day";
import { BookIcon, CupIcon, FlagIcon, PillIcon, WalkIcon } from "../common/icons";

export function CategoryIcon({ category }: { category: AnchorCategory }) {
  switch (category) {
    case "medication":
      return <PillIcon />;
    case "break":
      return <CupIcon />;
    case "study":
      return <BookIcon />;
    case "move":
      return <WalkIcon />;
    default:
      return <FlagIcon />;
  }
}

/** "In 25 minutes, at 14:20", "In about 3 hours, at 17:00", "Now", "Since 14:20" */
export function untilWords(mins: number, at: string): string {
  if (mins < 0) return `Since ${at}`;
  if (mins === 0) return "Now";
  if (mins < 100) return `In ${mins} ${mins === 1 ? "minute" : "minutes"}, at ${at}`;
  return `In about ${Math.round(mins / 60)} hours, at ${at}`;
}

const clock = (minutes: number) => {
  const m = ((minutes % 1440) + 1440) % 1440;
  return hhmm({ hour: Math.floor(m / 60), minute: m % 60 });
};

/** "Any time from 13:50 to 14:50 counts." */
export function windowWords(a: Pick<Anchor, "flexMinutes" | "time">): string {
  const at = minutesOfDay(a.time);
  return `Any time from ${clock(at - a.flexMinutes)} to ${clock(at + a.flexMinutes)} counts.`;
}
