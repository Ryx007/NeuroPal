"use client";
// A document's cover: its own picture when the server has one (kept on this
// device), else a jacket drawn from the title. Always decorative: the title
// stands beside it or under it.
import { memo, useMemo } from "react";
import { useCover } from "@/lib/neuropal/covers";
import { docId, type NPDocument } from "@/lib/neuropal/types";
import { COVER_ART_HEIGHT, COVER_WIDTH, coverFor } from "@/lib/tokens/cover.js";
import styles from "./common.module.css";

interface Jacket {
  background: string;
  ink: string;
  circles: [number, number, number, number][];
  lines: { width: number; points: number[] }[];
}

/** About how wide a word is in the covers' heavy type, in ems: rather too wide than too narrow. */
const emsOf = (word: string) => [...word].reduce((w, c) => w + (/[iljtfrI.,:;'’()-]/.test(c) ? 0.45 : /[mwMW—]/.test(c) ? 1 : /[^a-zß-ÿ]/.test(c) ? 0.82 : 0.68), 0);

/** The title's size in hundredths of the cover's width: smaller when its longest word wouldn't fit on a line. */
function titleSize(title: string): number {
  const words = title.match(/[^\s\-–—/]+[-–—/]*/g) ?? [title];
  return Math.max(4.5, Math.min(9.2, 84 / Math.max(...words.map(emsOf))));
}

export const Cover = memo(function Cover({ doc, className }: { doc: Pick<NPDocument, "title" | "meta" | "hasCover" | "ingestFinishedAt" | "_id" | "id">; className?: string }) {
  const picture = useCover(doc.hasCover ? docId(doc) : null, doc.ingestFinishedAt ?? "");
  const j = useMemo(() => coverFor(doc.title) as unknown as Jacket, [doc.title]);
  const author = doc.meta?.authors?.[0] ?? "";
  return (
    <span className={`${styles.cover} ${className ?? ""}`} style={{ background: j.background, color: j.ink }} aria-hidden="true">
      {picture ? (
        // eslint-disable-next-line @next/next/no-img-element -- a picture of the person's own document, from memory
        <img src={picture} alt="" draggable={false} />
      ) : (
        <>
          <svg viewBox={`0 0 ${COVER_WIDTH} ${COVER_ART_HEIGHT}`} preserveAspectRatio="xMidYMid slice" fill="none" stroke="currentColor" strokeOpacity="0.55">
            {j.circles.map(([cx, cy, r, w], i) => (
              <circle key={i} cx={cx} cy={cy} r={r} strokeWidth={w} />
            ))}
            {j.lines.map((l, i) => (
              <polyline key={i} points={l.points.join(" ")} strokeWidth={l.width} />
            ))}
          </svg>
          <span className={styles.coverWords}>
            <b style={{ fontSize: `${titleSize(doc.title)}cqw` }}>{doc.title}</b>
            {author ? <span>{author}</span> : null}
          </span>
        </>
      )}
    </span>
  );
});
