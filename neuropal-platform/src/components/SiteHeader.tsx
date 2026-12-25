"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import styles from "./chrome.module.css";

const NAV = [
  { href: "/learn/", label: "Learn" },
  { href: "/appearance/", label: "Make it yours" },
  { href: "/app/", label: "Open NeuroPal" },
];

export function SiteHeader() {
  const path = usePathname() || "/";
  return (
    <header className={styles.header}>
      <div className={`np-container ${styles.headerRow}`}>
        <Link href="/" className={`np-heading ${styles.wordmark}`} aria-current={path === "/" ? "page" : undefined}>
          NeuroPal
        </Link>
        <nav aria-label="Main">
          <ul className={styles.navList}>
            {NAV.map(({ href, label }) => {
              const here = path.replace(/\/*$/, "/");
              return (
                <li key={href}>
                  <Link href={href} className={styles.navLink} data-in={here.startsWith(href) || undefined} aria-current={here === href ? "page" : undefined}>
                    {label}
                  </Link>
                </li>
              );
            })}
          </ul>
        </nav>
      </div>
    </header>
  );
}
