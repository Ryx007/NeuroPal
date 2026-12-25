"use client";
// Files on their way up: one line each, gone when dismissed.
import Link from "next/link";
import { useId } from "react";
import { CloseIcon } from "@/components/app/common/icons";
import { readerHref } from "../common/appNav";
import { cancelUpload, clearFinished, dismissUpload, retryUpload, sizeLabel, type UploadItem } from "./uploads";
import styles from "./library.module.css";

export function UploadsPanel({ items }: { items: UploadItem[] }) {
  const ids = useId();
  if (!items.length) return null;
  const active = (u: UploadItem) => u.status === "uploading" || u.status === "waiting";
  const words = (u: UploadItem) => {
    if (u.status === "waiting") return "Waiting";
    if (u.status === "uploading") return `${u.total ? Math.round((u.loaded / u.total) * 100) : 0} % of ${sizeLabel(u.total)}`;
    if (u.status === "done") return "Added";
    return u.status === "cancelled" ? "Cancelled" : (u.error ?? "Not added");
  };
  return (
    <section className={styles.uploads} aria-label="Files being added">
      <ul>
        {items.map((u) => (
          <li key={u.key}>
            <div className={styles.uploadText}>
              <span id={`${ids}-${u.key}`}>{u.name}</span>
              <span className="np-muted np-small">{words(u)}</span>
              {active(u) ? <progress max={100} value={u.total ? (u.loaded / u.total) * 100 : 0} aria-labelledby={`${ids}-${u.key}`} /> : null}
            </div>
            {active(u) ? (
              <button type="button" className="np-btn np-btn--quiet np-btn--small" aria-label={`Cancel ${u.name}`} onClick={() => cancelUpload(u.key)}>
                Cancel
              </button>
            ) : null}
            {u.status === "done" && u.docId ? (
              <Link href={readerHref(u.docId)} className="np-btn np-btn--quiet np-btn--small" aria-label={`Open ${u.name}`}>
                Open
              </Link>
            ) : null}
            {u.status === "error" || u.status === "cancelled" ? (
              <button type="button" className="np-btn np-btn--quiet np-btn--small" aria-label={`Try ${u.name} again`} onClick={() => retryUpload(u.key)}>
                Try again
              </button>
            ) : null}
            {active(u) ? null : (
              <button type="button" className="np-icon-btn" aria-label={`Remove ${u.name} from this list`} onClick={() => dismissUpload(u.key)}>
                <CloseIcon />
              </button>
            )}
          </li>
        ))}
      </ul>
      {items.length > 2 && items.some((u) => !active(u)) ? (
        <button type="button" className="np-btn np-btn--quiet np-btn--small" onClick={clearFinished}>
          Clear the finished ones
        </button>
      ) : null}
    </section>
  );
}
