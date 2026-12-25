"use client";
import { useId, type ReactNode } from "react";
import { Switch } from "../common/bits";
import styles from "./settings.module.css";

/** A sentence that is on or off, with what it means below it. */
export function SwitchRow({ label, help, checked, disabled, onChange }: { label: string; help?: ReactNode; checked: boolean; disabled?: boolean; onChange: (on: boolean) => void }) {
  const id = useId();
  return (
    <div className={styles.switchRow}>
      <div>
        <p id={`${id}-label`}>{label}</p>
        {help ? (
          <p id={`${id}-help`} className="np-help">
            {help}
          </p>
        ) : null}
      </div>
      <Switch checked={checked} disabled={disabled} labelledBy={`${id}-label`} describedBy={help ? `${id}-help` : undefined} onChange={onChange} />
    </div>
  );
}
