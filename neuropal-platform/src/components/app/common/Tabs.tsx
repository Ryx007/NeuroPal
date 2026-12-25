"use client";
// A row of tabs (one tab stop, arrows move) and its panel. With `panels` all
// of them stay mounted, so that what was typed in one is still there later.
import { useId, type KeyboardEvent, type ReactNode } from "react";
import styles from "./common.module.css";

export interface Tab<T extends string> {
  id: T;
  label: ReactNode;
}

export function Tabs<T extends string>({
  label,
  tabs,
  value,
  onChange,
  children,
  panels,
  look = "line",
  className,
}: {
  label: string;
  tabs: Tab<T>[];
  value: T;
  onChange: (id: T) => void;
  children?: ReactNode;
  panels?: Record<T, ReactNode>;
  /** Words on a line, or as pills (they wrap well when there are many). */
  look?: "line" | "pills";
  className?: string;
}) {
  const id = useId();
  const onKey = (e: KeyboardEvent, i: number) => {
    const n = tabs.length;
    const to = { ArrowRight: (i + 1) % n, ArrowLeft: (i - 1 + n) % n, Home: 0, End: n - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    onChange(tabs[to].id);
    document.getElementById(`${id}-${tabs[to].id}`)?.focus();
  };
  return (
    <>
      <div role="tablist" aria-label={label} className={look === "pills" ? styles.pills : styles.tabs}>
        {tabs.map((t, i) => (
          <button
            key={t.id}
            id={`${id}-${t.id}`}
            type="button"
            role="tab"
            className={look === "pills" ? styles.pill : styles.tab}
            aria-selected={t.id === value}
            aria-controls={panels ? `${id}-panel-${t.id}` : `${id}-panel`}
            tabIndex={t.id === value ? 0 : -1}
            data-autofocus={t.id === value || undefined}
            onClick={() => onChange(t.id)}
            onKeyDown={(e) => onKey(e, i)}
          >
            {t.label}
          </button>
        ))}
      </div>
      {panels ? (
        tabs.map((t) => (
          <div key={t.id} id={`${id}-panel-${t.id}`} role="tabpanel" aria-labelledby={`${id}-${t.id}`} hidden={t.id !== value} className={className ?? styles.tabPanel}>
            {panels[t.id]}
          </div>
        ))
      ) : (
        <div id={`${id}-panel`} role="tabpanel" aria-labelledby={`${id}-${value}`} className={className ?? styles.tabPanel}>
          {children}
        </div>
      )}
    </>
  );
}
