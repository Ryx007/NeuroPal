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
            <b>{doc.title}</b>
            {author ? <span>{author}</span> : null}
          </span>
        </>
      )}
    </span>
  );
});
