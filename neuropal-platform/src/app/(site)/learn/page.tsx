import type { Metadata } from "next";
import Link from "next/link";
import styles from "./learn.module.css";

export const metadata: Metadata = {
  title: "Learn",
  description:
    "Science explained for every kind of mind: the same physics at three depths, examples from what you love, and the same calm structure in every lesson.",
};

const HOW = [
  { title: "See it", body: "A live picture you control. It moves only when you press Play." },
  { title: "Understand it", body: "The idea at your depth: Simple, Standard or Technical. All three are correct." },
  { title: "Through your interests", body: "The same idea told through music, video games or cooking." },
  { title: "Check yourself", body: "You try first. A hint next, and the answer when you ask. Nothing is scored." },
];

const SOON = [
  {
    title: "Standing waves and Chladni plates",
    body: "Why sand on a vibrating plate gathers into lines, and what those lines say about the plate.",
  },
  {
    title: "Light through a prism",
    body: "Why white light fans out into colours, and why violet bends more than red.",
  },
  {
    title: "Seeing with correlations",
    body: "How pairs of entangled photons can form an image that neither photon could make alone.",
  },
];

export default function LearnPage() {
  return (
    <div className={`np-container ${styles.page}`}>
      <header className={styles.head}>
        <h1 className="np-title np-page-title">Science, for every kind of mind</h1>
        <p className="np-lead">The same physics at the depth you choose, told through what you already love. No account needed.</p>
      </header>

      <section aria-labelledby="lessons-title" className={styles.section}>
        <h2 id="lessons-title" className="np-heading">
          Lessons
        </h2>
        <Link href="/learn/interference/" className={`np-panel ${styles.lesson}`}>
          <span className="np-title">Two-source interference</span>
          <span>Why two sets of ripples make stripes. A ripple tank you control, three depths of explanation, and one question to check yourself.</span>
          <span className="np-muted">Waves, about 10 minutes</span>
        </Link>
      </section>

      <section aria-labelledby="how-title" className={styles.section}>
        <h2 id="how-title" className="np-heading">
          Every lesson has the same four steps
        </h2>
        <ol className={styles.how}>
          {HOW.map((h) => (
            <li key={h.title}>
              <h3>{h.title}</h3>
              <p>{h.body}</p>
            </li>
          ))}
        </ol>
      </section>

      <section aria-labelledby="soon-title" className={styles.section}>
        <h2 id="soon-title" className="np-heading">
          Planned, not here yet
        </h2>
        <ul className={styles.soon}>
          {SOON.map((s) => (
            <li key={s.title}>
              <b>{s.title}.</b> {s.body}
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
