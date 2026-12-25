import Link from "next/link";
import styles from "./chrome.module.css";

const LINKS = [
  { href: "/learn/", label: "Learn" },
  { href: "/appearance/", label: "Make it yours" },
  { href: "/privacy/", label: "Privacy" },
];

export function SiteFooter() {
  return (
    <footer className={styles.footer}>
      <div className={`np-container ${styles.footerRow}`}>
        <p className="np-muted">NeuroPal began as one physicist’s own study tool. No ads, no streaks, and your data is never sold or used to train a model.</p>
        <nav aria-label="Footer">
          <ul className={styles.navList}>
            {LINKS.map((l) => (
              <li key={l.href}>
                <Link href={l.href} className={styles.navLink}>
                  {l.label}
                </Link>
              </li>
            ))}
          </ul>
        </nav>
      </div>
    </footer>
  );
}
