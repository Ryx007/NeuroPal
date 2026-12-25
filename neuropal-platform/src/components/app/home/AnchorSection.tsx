"use client";
// The next anchor: what it is, how long until then (minutes, not seconds),
// and the time around it that counts. The one raised panel of the page.
import { useId } from "react";
import { hhmm, minutesUntil, setAnchorStatus, type Anchor } from "@/lib/neuropal/day";
import type { TileSize } from "@/lib/neuropal/look";
import { announce } from "../common/announce";
import { ChevronRightIcon } from "../common/icons";
import { CategoryIcon, untilWords, windowWords } from "./anchorBits";
import styles from "./home.module.css";

export function AnchorSection({ size, anchor, now, quiet, onAll }: { size: TileSize; anchor: Anchor; now: Date; /** Overwhelmed: no raised panel, no filled button. */ quiet: boolean; onAll: () => void }) {
  const id = useId();
  const when = untilWords(minutesUntil(anchor, now), hhmm(anchor.time));
  const title = (
    <h2 id={id} className="np-heading">
      <span className="np-sr-only">Next: </span>
      {anchor.title}
    </h2>
  );
  if (size === "S") {
    return (
      <section aria-labelledby={id}>
        <button type="button" className={styles.rowLink} onClick={onAll}>
          <CategoryIcon category={anchor.category} />
          <span className={styles.rowText}>
            {title}
            <span className="np-muted">{when}</span>
          </span>
          <ChevronRightIcon />
        </button>
      </section>
    );
  }
  return (
    <section className={quiet ? styles.anchorQuiet : `np-panel ${styles.anchor}`} aria-labelledby={id}>
      <div className={styles.anchorTop}>
        <CategoryIcon category={anchor.category} />
        <div>
          {title}
          <p className={styles.when}>{when}</p>
          {anchor.subtitle ? <p>{anchor.subtitle}</p> : null}
          {anchor.flexMinutes ? <p className="np-muted">{windowWords(anchor)}</p> : null}
        </div>
      </div>
      <div className={styles.actions}>
        <button
          type="button"
          className={quiet ? "np-btn np-btn--ghost" : "np-btn"}
          onClick={() => {
            setAnchorStatus(anchor.id, "done");
            announce(`${anchor.title}: done for today.`);
          }}
        >
          Done<span className="np-sr-only"> with {anchor.title}</span>
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={onAll}>
          All anchors
        </button>
      </div>
    </section>
  );
}
