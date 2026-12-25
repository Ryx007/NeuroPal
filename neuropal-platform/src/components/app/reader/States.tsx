"use client";
// What the page area shows when there is no page: opening, being prepared, a
// problem; and the quiet last page of a finished document.
import Link from "next/link";
import { useEffect, useState } from "react";
import { ROUTES } from "@/components/app/common/appNav";
import { Cover } from "@/components/app/common/Cover";
import { RefreshIcon } from "@/components/app/common/icons";
import { percent, stageWords } from "@/lib/neuropal/reader/format";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

/** Grey lines after a moment, a word after two seconds, a way out after ten. */
export function Opening() {
  const [stage, setStage] = useState(0);
  useEffect(() => {
    const t = [window.setTimeout(() => setStage(1), 2000), window.setTimeout(() => setStage(2), 10000)];
    return () => t.forEach((x) => window.clearTimeout(x));
  }, []);
  return (
    <div className={styles.opening} aria-busy="true">
      <div className={styles.greyLines} aria-hidden="true">
        {Array.from({ length: 11 }, (_, i) => (
          <i key={i} />
        ))}
      </div>
      <p role="status">{stage ? "Opening…" : ""}</p>
      {stage === 2 ? (
        <Link href={ROUTES.library} className="np-btn np-btn--ghost">
          Back to the library
        </Link>
      ) : null}
    </div>
  );
}

export function Preparing() {
  const r = useReader();
  const doc = useReading((s) => s.doc);
  if (!doc) return null;
  const done = typeof doc.progress === "number" ? doc.progress : 0;
  return (
    <section className={styles.notice} aria-labelledby="reader-preparing">
      <Cover doc={doc} className={styles.noticeCover} />
      <h2 id="reader-preparing" className="np-heading">
        {doc.title}
      </h2>
      <p role="status">Preparing: {percent(done)}</p>
      <p className="np-muted">{stageWords(doc.status)}. It opens by itself as soon as there is text.</p>
      <div className={styles.actions}>
        {r.originals ? (
          <button type="button" className="np-btn" onClick={() => r.showOriginal(1)}>
            Look at the original pages
          </button>
        ) : null}
        <Link href={ROUTES.library} className="np-btn np-btn--ghost">
          Back to the library
        </Link>
      </div>
    </section>
  );
}

export function ProblemView() {
  const r = useReader();
  const problem = useReading((s) => s.problem);
  const doc = useReading((s) => s.doc);
  if (!problem) return null;
  const failed = problem.kind === "failed";
  return (
    <section className={styles.notice} aria-labelledby="reader-problem">
      {doc ? <Cover doc={doc} className={styles.noticeCover} /> : null}
      <div role="alert">
        <h2 id="reader-problem" className="np-heading">
          {problem.text}
        </h2>
      </div>
      {problem.detail ? (
        <details className="np-muted">
          <summary>What the server said</summary>
          <code>{problem.detail}</code>
        </details>
      ) : null}
      <div className={styles.actions}>
        {failed ? (
          <button type="button" className="np-btn" onClick={() => void r.processAgain()}>
            <RefreshIcon />
            Process again
          </button>
        ) : problem.kind !== "missing" ? (
          <button type="button" className="np-btn" onClick={() => r.retry()}>
            <RefreshIcon />
            Try again
          </button>
        ) : null}
        {failed && r.originals ? (
          <button type="button" className="np-btn np-btn--ghost" onClick={() => r.showOriginal(1)}>
            Look at the original pages
          </button>
        ) : null}
        <Link href={ROUTES.library} className={problem.kind === "missing" ? "np-btn" : "np-btn np-btn--ghost"}>
          Back to the library
        </Link>
      </div>
    </section>
  );
}

export function EndPage() {
  const r = useReader();
  const finished = useReading((s) => s.finished);
  const title = useReading((s) => s.doc?.title ?? "");
  if (!finished) return null;
  return (
    <section className={styles.end} aria-labelledby="reader-end">
      <h2 id="reader-end" className="np-title">
        You finished “{title}”.
      </h2>
      <div className={styles.actions}>
        <Link href={ROUTES.library} className="np-btn">
          Back to the library
        </Link>
        <button type="button" className="np-btn np-btn--ghost" onClick={() => r.open("study")}>
          Study
        </button>
        <button type="button" className="np-btn np-btn--ghost" onClick={() => r.readAgain()}>
          Read again
        </button>
      </div>
    </section>
  );
}
