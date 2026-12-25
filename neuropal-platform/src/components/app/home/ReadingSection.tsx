"use client";
// Continue reading: the document read last that isn’t finished. The row opens
// it; the round button reads it aloud.
import Link from "next/link";
import { useEffect, useId, type CSSProperties } from "react";
import { ensureLibrary, useLibrary } from "@/lib/neuropal/library";
import type { TileSize } from "@/lib/neuropal/look";
import { unfinishedReading } from "@/lib/neuropal/palLogic";
import { usePrefs } from "@/lib/neuropal/prefs";
import { docFacts } from "@/lib/neuropal/reader/docFacts";
import type { NPDocument } from "@/lib/neuropal/types";
import { readerHref, ROUTES } from "../common/appNav";
import { Cover } from "../common/Cover";
import { useLastChapter } from "../common/useLastChapter";
import { ListenIcon } from "../reader/icons";
import styles from "./home.module.css";

export function ReadingSection({ size }: { size: TileSize }) {
  const id = useId();
  const { docs, error } = useLibrary();
  useEffect(() => {
    void ensureLibrary();
  }, []);
  const doc = docs ? unfinishedReading(docs) : null;
  return (
    <section aria-labelledby={id}>
      <h2 id={id} className="np-heading">
        Continue reading
      </h2>
      {doc ? (
        <Row doc={doc} size={size} />
      ) : docs ? (
        <Link href={ROUTES.library} className="np-btn np-btn--ghost">
          Choose something to read
        </Link>
      ) : error ? (
        <p className="np-muted" role="status">
          Your library can’t be reached right now.
        </p>
      ) : (
        <span className={styles.wait} aria-hidden="true" />
      )}
    </section>
  );
}

function Row({ doc, size }: { doc: NPDocument; size: TileSize }) {
  const { wordsPerMinute } = usePrefs();
  const f = docFacts(doc, wordsPerMinute);
  const chapter = useLastChapter(f.id);
  return (
    <div className={styles.reading} data-size={size}>
      <Link href={readerHref(f.id)} className={styles.readingLink}>
        {size === "S" ? null : <Cover doc={doc} className={styles.cover} />}
        <span className={styles.rowText}>
          <b>{f.title}</b>
          {chapter ? <span>{chapter}</span> : null}
          <span className="np-muted">{f.line}</span>
          {size === "L" ? <span className={styles.progress} style={{ "--read": f.read } as CSSProperties} aria-hidden="true" /> : null}
        </span>
      </Link>
      <Link href={readerHref(f.id, "listen")} className={styles.listen} aria-label={`Listen to ${f.title}`} title="Listen">
        <ListenIcon />
      </Link>
    </div>
  );
}
