"use client";
// The document read last, one tap from going on.
import Link from "next/link";
import type { CSSProperties } from "react";
import { docFacts } from "@/lib/neuropal/reader/docFacts";
import type { NPDocument } from "@/lib/neuropal/types";
import { readerHref } from "../common/appNav";
import { Cover } from "../common/Cover";
import { useLastChapter } from "../common/useLastChapter";
import { ListenIcon } from "../reader/icons";
import styles from "./library.module.css";

export function ContinueCard({ doc, wpm }: { doc: NPDocument; wpm: number }) {
  const f = docFacts(doc, wpm);
  const chapter = useLastChapter(f.id);
  return (
    <section className={styles.continue} aria-labelledby="library-continue">
      <h2 id="library-continue" className="np-sr-only">
        Continue reading
      </h2>
      <Link href={readerHref(f.id)} className={styles.continueCover} tabIndex={-1} aria-hidden="true">
        <Cover doc={doc} />
      </Link>
      <div className={styles.continueText}>
        <p className="np-heading">{f.title}</p>
        {f.author ? <p className="np-muted">{f.author}</p> : null}
        <p>{[chapter, f.line].filter(Boolean).join(", ")}</p>
        <span className={styles.progress} style={{ "--read": f.read } as CSSProperties} aria-hidden="true" />
        <div className={styles.continueActions}>
          <Link href={readerHref(f.id)} className="np-btn">
            Read
          </Link>
          <Link href={readerHref(f.id, "listen")} className="np-btn np-btn--ghost">
            <ListenIcon />
            Listen
          </Link>
        </div>
      </div>
    </section>
  );
}
