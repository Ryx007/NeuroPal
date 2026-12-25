"use client";
// One line that says what just happened, with Undo where there is one. Six
// seconds, longer while the pointer or the focus is on it. Shown over the
// page, or inside the sheet that is open (what is behind a modal can't be
// pressed).
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

export function ToastView() {
  const r = useReader();
  const toast = useReading((s) => s.toast);
  if (!toast) return null;
  return (
    <div
      className={styles.toast}
      onPointerEnter={() => r.holdToast(true)}
      onPointerLeave={() => r.holdToast(false)}
      onFocus={() => r.holdToast(true)}
      onBlur={() => r.holdToast(false)}
    >
      <span>{toast.text}</span>
      {toast.undo ? (
        <button type="button" onClick={() => r.undo()}>
          Undo
        </button>
      ) : null}
    </div>
  );
}
