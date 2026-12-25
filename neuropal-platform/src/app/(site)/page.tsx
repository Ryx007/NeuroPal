import Link from "next/link";
import type { CSSProperties } from "react";
import { Hero } from "@/components/home/Hero";
import { ArrowUpRight } from "@/components/icons";
import { FEATURES, PRINCIPLES, RESEARCH } from "@/content/home";
import { SIGNAL_BASES, SIGNAL_PRESETS } from "@/lib/appearance";
import styles from "./home.module.css";

const LOOKS = Object.entries(SIGNAL_PRESETS).map(([name, s]) => {
  const b = SIGNAL_BASES[s.base];
  return { name, style: { "--bg": b.surface, "--accent": s.acc } as CSSProperties };
});

export default function HomePage() {
  return (
    <>
      <Hero />

      <section className="np-container np-section" aria-labelledby="does-title">
        <h2 id="does-title" className="np-title">
          One place to read
        </h2>
        <div className={styles.does}>
          <dl className={styles.rows}>
            {FEATURES.map((f) => (
              <div key={f.title}>
                <dt>{f.title}</dt>
                <dd>{f.body}</dd>
              </div>
            ))}
          </dl>
          <div className={`np-panel ${styles.demo}`} aria-hidden="true">
            <p>
              The correlation term <span className={styles.word}>survives</span> even when each arm is incoherent.
            </p>
            <p className="np-muted">Page 12 of 38</p>
          </div>
        </div>
        <p>
          It runs in the browser, on Android and on iPhone and iPad. New accounts need an invite for now.{" "}
          <Link href="/app/">Open NeuroPal</Link>
        </p>
      </section>

      <section className={`np-container np-section ${styles.two}`} aria-label="Learn, and make it yours">
        <div>
          <h2 className="np-title">Science at your depth</h2>
          <p>
            Short lessons that explain the same physics at three depths, all of them correct, through music, video games or cooking. You try
            first; a hint comes next, and the answer when you ask. Nothing is scored, and no account is needed.
          </p>
          <Link href="/learn/" className="np-btn np-btn--ghost">
            See the lessons
          </Link>
        </div>
        <div>
          <h2 className="np-title">Two skins, and any colour</h2>
          <p>Quiet glass, or a piece of lab equipment. Start from a ready-made look, or say what you want and Pal shows it to you first.</p>
          <ul className={styles.looks} aria-label="Ready-made looks">
            {LOOKS.map((l) => (
              <li key={l.name}>
                <span className={styles.look} style={l.style} aria-hidden="true">
                  <i />
                </span>
                {l.name}
              </li>
            ))}
          </ul>
          <Link href="/appearance/" className="np-btn np-btn--ghost">
            Make it yours
          </Link>
        </div>
      </section>

      <section className="np-container np-section" aria-labelledby="rules-title">
        <h2 id="rules-title" className="np-title">
          Rules that don’t bend
        </h2>
        <ul className={styles.rules}>
          {PRINCIPLES.map((p) => (
            <li key={p.title}>
              <h3 className="np-heading">{p.title}</h3>
              <p>{p.body}</p>
            </li>
          ))}
        </ul>
        <p>
          <Link href="/privacy/" className={styles.more}>
            What is kept, and where
          </Link>
        </p>
      </section>

      <section className="np-container np-section" aria-labelledby="research-title">
        <h2 id="research-title" className="np-title">
          The research behind it
        </h2>
        <p className={styles.lead}>Some of these studies are large, some are small and early. The links let you judge for yourself.</p>
        <ul className={styles.research}>
          {RESEARCH.map((r) => (
            <li key={r.title}>
              <h3 className="np-heading">{r.title}</h3>
              <p>{r.finding}</p>
              <p>
                <b>{r.status}:</b> {r.use}
              </p>
              <ul>
                {r.sources.map((s) => (
                  <li key={s.url}>
                    <a href={s.url}>
                      {s.cite}
                      <ArrowUpRight />
                    </a>
                  </li>
                ))}
              </ul>
            </li>
          ))}
        </ul>
      </section>
    </>
  );
}
