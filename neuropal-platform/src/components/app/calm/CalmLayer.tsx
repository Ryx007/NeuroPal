"use client";
// The calming steps over whatever is open: a full-screen dialog on top of
// every other one. The Back button (and gesture) of a phone closes it.
import { useCallback, useEffect, useRef, useState } from "react";
import { CALM_EVENT } from "../common/appNav";
import { CalmView } from "./CalmView";
import styles from "./layer.module.css";

export function CalmLayer() {
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDialogElement>(null);
  const from = useRef<HTMLElement | null>(null);
  /** A step in the history was made for this layer and is still there. */
  const stepped = useRef(false);

  useEffect(() => {
    const show = () => {
      if (ref.current?.open) return;
      from.current = document.activeElement instanceof HTMLElement ? document.activeElement : null;
      setOpen(true);
      window.history.pushState({ npCalm: true }, "");
      stepped.current = true;
    };
    const back = () => {
      if (!stepped.current) return;
      stepped.current = false;
      setOpen(false);
    };
    window.addEventListener(CALM_EVENT, show);
    window.addEventListener("popstate", back);
    return () => {
      window.removeEventListener(CALM_EVENT, show);
      window.removeEventListener("popstate", back);
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    if (open && !d.open) d.showModal();
    else if (!open && d.open) {
      d.close();
      from.current?.focus({ preventScroll: true });
    }
  }, [open]);

  const done = useCallback(() => {
    setOpen(false);
    if (stepped.current) {
      stepped.current = false;
      window.history.back();
    }
  }, []);

  return (
    <dialog
      ref={ref}
      className={styles.layer}
      aria-label="Calming steps"
      onCancel={(e) => {
        e.preventDefault();
        done();
      }}
    >
      {open ? <CalmView onDone={done} /> : null}
    </dialog>
  );
}
