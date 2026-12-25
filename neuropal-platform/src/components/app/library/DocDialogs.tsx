"use client";
// Rename, details, and deleting: the one thing here that can't come back, so
// it asks.
import { useEffect, useId, useState, type FormEvent } from "react";
import { announce } from "@/components/app/common/announce";
import { Dialog } from "@/components/app/common/Dialog";
import { errorText } from "@/lib/neuropal/client";
import { renameDocument } from "@/lib/neuropal/documents";
import { patchDocument, removeDocument } from "@/lib/neuropal/library";
import { usePrefs } from "@/lib/neuropal/prefs";
import { docFacts } from "@/lib/neuropal/reader/docFacts";
import { typeLabel } from "@/lib/neuropal/reader/format";
import { docId, type NPDocument } from "@/lib/neuropal/types";
import styles from "./library.module.css";

const date = (iso: string | null | undefined) => (iso ? new Date(iso).toLocaleDateString(undefined, { day: "numeric", month: "long", year: "numeric" }) : "");

export function RenameDialog({ doc, onClose }: { doc: NPDocument | null; onClose: () => void }) {
  const id = useId();
  return (
    <Dialog open={!!doc} onClose={onClose} title="Rename" labelledBy={`${id}-t`}>
      {doc ? <RenameForm key={docId(doc)} id={id} doc={doc} onClose={onClose} /> : null}
    </Dialog>
  );
}

function RenameForm({ id, doc, onClose }: { id: string; doc: NPDocument; onClose: () => void }) {
  const [title, setTitle] = useState(doc.title || "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const t = title.trim();
    if (!t) return setError("A document needs a title.");
    if (busy) return;
    setBusy(true);
    try {
      const updated = await renameDocument(docId(doc), t);
      patchDocument(docId(doc), { title: updated.title });
      announce(`Renamed to “${updated.title}”.`);
      onClose();
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };
  return (
    <form onSubmit={(e) => void submit(e)} className={styles.form}>
      <div>
        <label htmlFor={`${id}-title`} className="np-field-label">
          Title
        </label>
        <input
          id={`${id}-title`}
          className="np-input"
          value={title}
          maxLength={500}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${id}-e` : undefined}
          onChange={(e) => (setTitle(e.target.value), setError(null))}
          onFocus={(e) => e.target.select()}
          data-autofocus
        />
        {error ? (
          <p id={`${id}-e`} className="np-help" role="alert">
            {error}
          </p>
        ) : null}
      </div>
      <div className={styles.formActions}>
        <button type="submit" className="np-btn" aria-disabled={busy || undefined}>
          {busy ? "Saving…" : "Save"}
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={onClose}>
          Cancel
        </button>
      </div>
    </form>
  );
}

export function DetailsDialog({ doc, saved, onClose }: { doc: NPDocument | null; saved: boolean; onClose: () => void }) {
  const id = useId();
  const { wordsPerMinute } = usePrefs();
  const f = doc ? docFacts(doc, wordsPerMinute) : null;
  const facts: [string, string][] = doc && f
    ? ([
        ["Author", f.author],
        ["Kind", typeLabel(doc.type)],
        ["Length", [doc.pageCount ? `${doc.pageCount.toLocaleString()} pages` : "", doc.wordCount ? `${doc.wordCount.toLocaleString()} words` : ""].filter(Boolean).join(", ")],
        ["Reading", f.line],
        ["Last read", date(doc.lastReadAt)],
        ["Added", date(doc.createdAt)],
        ["Without a connection", saved ? "Opens: it is saved on this device" : "Not saved on this device"],
      ] as [string, string][]).filter(([, v]) => v)
    : [];
  return (
    <Dialog open={!!doc} onClose={onClose} title={f?.title ?? ""} labelledBy={`${id}-t`}>
      <dl className={styles.facts}>
        {facts.map(([k, v]) => (
          <div key={k}>
            <dt>{k}</dt>
            <dd>{v}</dd>
          </div>
        ))}
      </dl>
    </Dialog>
  );
}

export function DeleteDialog({ docs, onClose, onDone }: { docs: NPDocument[] | null; onClose: () => void; onDone: () => void }) {
  const id = useId();
  const one = docs?.length === 1 ? docs[0].title : null;
  return (
    <Dialog open={!!docs} onClose={onClose} title={one ? "Delete this document?" : `Delete ${docs?.length ?? 0} documents?`} labelledBy={`${id}-t`} describedBy={`${id}-d`}>
      {docs ? <DeleteBody key={docs.map(docId).join()} id={id} docs={docs} one={one} onClose={onClose} onDone={onDone} /> : null}
    </Dialog>
  );
}

function DeleteBody({ id, docs, one, onClose, onDone }: { id: string; docs: NPDocument[]; one: string | null; onClose: () => void; onDone: () => void }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    if (!busy) return;
    let alive = true;
    void (async () => {
      try {
        for (const d of docs) await removeDocument(docId(d));
        announce(one ? `“${one}” deleted.` : `${docs.length} documents deleted.`);
        if (alive) onDone();
      } catch (e) {
        if (!alive) return;
        setError(errorText(e));
        setBusy(false);
      }
    })();
    return () => {
      alive = false;
    };
  }, [busy, docs, one, onDone]);
  return (
    <>
      <p id={`${id}-d`}>
        {one ? `“${one}” goes` : "They go"} from your server and every device, with highlights, notes and questions. This can’t be undone.
      </p>
      {error ? <p role="alert">{error}</p> : null}
      <div className={styles.formActions}>
        <button type="button" className="np-btn" aria-disabled={busy || undefined} onClick={() => setBusy(true)}>
          {busy ? "Deleting…" : "Delete"}
        </button>
        <button type="button" className="np-btn np-btn--quiet" onClick={onClose} data-autofocus>
          Keep {one ? "it" : "them"}
        </button>
      </div>
    </>
  );
}
