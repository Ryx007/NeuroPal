"use client";
// A password with an eye in the field: shown while it is pressed in, hidden
// again when the form is sent (the parent clears it).
import { useState } from "react";
import { EyeIcon, EyeOffIcon } from "./icons";
import styles from "./common.module.css";

export function PasswordField({ id, value, onChange, autoComplete, invalid, describedBy }: { id: string; value: string; onChange: (v: string) => void; autoComplete: "current-password" | "new-password"; invalid?: boolean; describedBy?: string }) {
  const [shown, setShown] = useState(false);
  return (
    <div className={styles.password}>
      <input id={id} className="np-input" type={shown ? "text" : "password"} autoComplete={autoComplete} spellCheck={false} autoCapitalize="none" value={value} aria-invalid={invalid || undefined} aria-describedby={describedBy} onChange={(e) => onChange(e.target.value)} />
      <button type="button" className="np-icon-btn" aria-label="Show the password" aria-pressed={shown} title={shown ? "Hide the password" : "Show the password"} onClick={() => setShown(!shown)}>
        {shown ? <EyeOffIcon /> : <EyeIcon />}
      </button>
    </div>
  );
}
