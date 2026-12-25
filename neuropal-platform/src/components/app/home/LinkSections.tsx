"use client";
// Two sections that are one row each and lead to Pal: the focus time he
// sits through, and himself with a line for this moment.
import Link from "next/link";
import { currentState, type DayData } from "@/lib/neuropal/day";
import { palLine, type PalLook, type TileSize } from "@/lib/neuropal/look";
import { helloFor, leftLabel, moodFor, shorten } from "@/lib/neuropal/palLogic";
import { useSit } from "@/lib/neuropal/palState";
import { ROUTES } from "../common/appNav";
import { ChevronRightIcon, SitIcon } from "../common/icons";
import { PalAvatar } from "../common/PalAvatar";
import { useNow } from "../common/useNow";
import styles from "./home.module.css";

export function FocusSection({ pal }: { pal: PalLook }) {
  const { sit } = useSit();
  const now = useNow(15_000);
  const running = sit && !sit.endedAt;
  return (
    <section aria-label="Focus">
      <Link href={`${ROUTES.pal}?tool=sit`} className={styles.rowLink}>
        <SitIcon />
        <span className={styles.rowText}>
          <b>{running ? leftLabel(sit.endsAt, now) : `Sit with ${pal.name}`}</b>
          <span className="np-muted">{running ? sit.label || `${pal.name} is sitting with you` : sit ? "Done. Want to note it?" : "Quiet company for 10, 25 or 45 minutes"}</span>
        </span>
        <ChevronRightIcon />
      </Link>
    </section>
  );
}

export function PalSection({ size, pal, day }: { size: TileSize; pal: PalLook; day: DayData }) {
  const now = new Date(useNow(60_000));
  const state = currentState(day, now);
  const open = day.tasks.find((t) => !t.done);
  return (
    <section aria-label={pal.name}>
      <Link href={ROUTES.pal} className={styles.rowLink}>
        <PalAvatar pal={pal} size={size === "S" ? 44 : 64} mood={moodFor(state)} />
        <span className={styles.rowText}>{state !== "red" && open ? palLine(pal, `“${shorten(open.title)}”`) : helloFor(pal, state)}</span>
        <ChevronRightIcon />
      </Link>
    </section>
  );
}
