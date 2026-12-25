"use client";
// The app's service worker, and the one line it may ever show: a new version
// is ready. It never reloads by itself: someone may be in the middle of a
// page or a sentence.
import { useEffect, useState } from "react";
import { BASE_PATH } from "@/lib/basePath";
import { RefreshIcon } from "./icons";
import styles from "../shell.module.css";

const HOUR = 3600000;

export function Updates() {
  const [waiting, setWaiting] = useState<ServiceWorker | null>(null);

  useEffect(() => {
    if (process.env.NODE_ENV !== "production" || !("serviceWorker" in navigator)) return;
    let alive = true;
    let asked = Date.now();
    let registration: ServiceWorkerRegistration | null = null;

    /** Installed beside the version that is running: it can take over. */
    const offer = (worker: ServiceWorker | null) => {
      if (alive && worker?.state === "installed" && navigator.serviceWorker.controller) setWaiting(worker);
    };
    const watch = (worker: ServiceWorker | null) => worker?.addEventListener("statechange", () => offer(worker));

    navigator.serviceWorker.register(`${BASE_PATH}/app/sw.js`, { scope: `${BASE_PATH}/app/`, updateViaCache: "none" }).then(
      (r) => {
        if (!alive) return;
        registration = r;
        offer(r.waiting);
        watch(r.installing);
        r.addEventListener("updatefound", () => watch(r.installing));
        // The reading fonts and KaTeX, when nothing else needs the line.
        window.setTimeout(() => (r.active ?? navigator.serviceWorker.controller)?.postMessage("fetch-the-rest"), 8000);
      },
      () => undefined, // an http:// address on the home network has none: the app works without
    );

    // An app that stays open for days still hears of a new version.
    const look = () => {
      if (document.hidden || Date.now() - asked < HOUR) return;
      asked = Date.now();
      registration?.update().catch(() => undefined);
    };
    document.addEventListener("visibilitychange", look);
    return () => {
      alive = false;
      document.removeEventListener("visibilitychange", look);
    };
  }, []);

  if (!waiting) return null;
  return (
    <div className={styles.notice}>
      <p role="status">A new version is ready.</p>
      <button
        type="button"
        className="np-btn np-btn--ghost np-btn--small"
        onClick={() => {
          navigator.serviceWorker.addEventListener("controllerchange", () => window.location.reload(), { once: true });
          waiting.postMessage("take-over");
        }}
      >
        <RefreshIcon />
        Reload
      </button>
    </div>
  );
}
