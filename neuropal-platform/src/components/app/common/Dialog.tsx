"use client";
// A modal on the native <dialog>: focus stays inside, the page behind is
// inert, focus goes back to whatever opened it. On a phone it comes from
// below (a grip, a title, Close); from 700 px it is a dialog in the middle.
// Escape and a press on the backdrop close it, but only a press that began
// there: selecting text past the edge doesn't. Content mounts only while
// open, so every opening starts fresh.
import { useEffect, useRef, type ReactNode } from "react";
import { CloseIcon } from "./icons";
import styles from "./common.module.css";

export interface DialogProps {
  open: boolean;
  onClose: () => void;
  /** The heading, beside Close. Without it the content brings its own (labelledBy). */
  title?: string;
  /** id of the visible heading. */
  labelledBy: string;
  describedBy?: string;
  /** Wider, for two columns. */
  wide?: boolean;
  /** As tall as it may be, for content with its own scrolling (lists, a chat). */
  tall?: boolean;
  /** The page behind stays bright: what is changed here shows there. */
  clear?: boolean;
  closeLabel?: string;
  children: ReactNode;
}

export function Dialog({ open, onClose, title, labelledBy, describedBy, wide, tall, clear, closeLabel = "Close", children }: DialogProps) {
  const ref = useRef<HTMLDialogElement>(null);
  const returnTo = useRef<HTMLElement | null>(null);
  const pressed = useRef(false);
  const onCloseRef = useRef(onClose);

  useEffect(() => {
    onCloseRef.current = onClose;
  }, [onClose]);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (open && !d.open) {
      returnTo.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
      d.showModal();
      // Content can name its first stop with data-autofocus (else the browser
      // picks the first focusable element: the close button).
      d.querySelector<HTMLElement>("[data-autofocus]")?.focus();
    } else if (!open && d.open) {
      d.close();
    }
  }, [open]);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    const onCancel = (e: Event) => {
      e.preventDefault(); // Escape: the parent decides (it may want to keep a draft)
      onCloseRef.current();
    };
    const onNativeClose = () => {
      const el = returnTo.current;
      returnTo.current = null;
      if (el && el.isConnected) el.focus({ preventScroll: true });
    };
    d.addEventListener("cancel", onCancel);
    d.addEventListener("close", onNativeClose);
    return () => {
      d.removeEventListener("cancel", onCancel);
      d.removeEventListener("close", onNativeClose);
      if (d.open) d.close();
    };
  }, []);

  return (
    <dialog
      ref={ref}
      className={[styles.dialog, wide ? styles.dialogWide : "", tall ? styles.dialogTall : "", clear ? styles.dialogClear : ""].filter(Boolean).join(" ")}
      aria-labelledby={labelledBy}
      aria-describedby={describedBy}
      onPointerDown={(e) => {
        // Only the backdrop: the dialog box itself has no padding of its own.
        pressed.current = e.target === e.currentTarget;
      }}
      onClick={(e) => {
        if (pressed.current && e.target === e.currentTarget) onClose();
        pressed.current = false;
      }}
    >
      {open ? (
        <div className={styles.dialogBox}>
          <span className={styles.grip} aria-hidden="true" />
          <div className={title ? styles.dialogHead : styles.dialogCorner}>
            {title ? (
              <h2 id={labelledBy} className="np-heading">
                {title}
              </h2>
            ) : null}
            <button type="button" className="np-icon-btn" onClick={onClose} aria-label={closeLabel}>
              <CloseIcon />
            </button>
          </div>
          <div className={styles.dialogBody}>{children}</div>
        </div>
      ) : null}
    </dialog>
  );
}
