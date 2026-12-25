"use client";
// The library: going on where you stopped, then every document as a cover or
// a row. Searching, sorting and filtering happen here, on the list that is
// already on the screen, so they work without a connection too. While
// something is being prepared the list is asked for again, one request after
// the other, and only while someone is looking.
import { useCallback, useEffect, useId, useMemo, useRef, useState } from "react";
import { announce } from "@/components/app/common/announce";
import { CheckIcon, CloseIcon, PlusIcon, RefreshIcon, TrashIcon } from "@/components/app/common/icons";
import { errorText } from "@/lib/neuropal/client";
import { reingestDocument, saveProgress } from "@/lib/neuropal/documents";
import { addDocument, ensureLibrary, isProcessing, patchDocument, refreshLibrary, useLibrary } from "@/lib/neuropal/library";
import { removeSaved, savedIds } from "@/lib/neuropal/offline";
import { resumeDocument } from "@/lib/neuropal/palLogic";
import { setPrefs, usePrefs, type LibrarySort } from "@/lib/neuropal/prefs";
import { searchQuery, searchWord } from "@/lib/neuropal/reader/core";
import { docFacts } from "@/lib/neuropal/reader/docFacts";
import { keepNow } from "@/lib/neuropal/reader/keep";
import { docId, type NPDocument } from "@/lib/neuropal/types";
import { useMedia } from "@/lib/store";
import { usePopover } from "../common/usePopover";
import { CoversIcon, ListIcon, MoreIcon, SearchIcon } from "../reader/icons";
import { ContinueCard } from "./ContinueCard";
import { DeleteDialog, DetailsDialog, RenameDialog } from "./DocDialogs";
import { DocItem } from "./DocItem";
import type { DocAction } from "./DocMenu";
import { ACCEPT_ATTR, ACCEPTED_WORDS, addFiles, onUploadDone, onUploadFailed, useUploads } from "./uploads";
import { UploadsPanel } from "./UploadsPanel";
import styles from "./library.module.css";

type Filter = "all" | "unread" | "reading" | "finished" | "pdf" | "epub" | "notes";

const read = (d: NPDocument) => d.readingProgress ?? 0;
const FILTERS: { key: Filter; label: string; match: (d: NPDocument) => boolean }[] = [
  { key: "all", label: "All", match: () => true },
  { key: "reading", label: "Reading", match: (d) => read(d) > 0 && read(d) < 0.995 },
  { key: "unread", label: "Unread", match: (d) => read(d) === 0 },
  { key: "finished", label: "Finished", match: (d) => read(d) >= 0.995 },
  { key: "pdf", label: "PDF", match: (d) => d.type === "pdf" || d.type === "arxiv" || d.type === "djvu" },
  { key: "epub", label: "EPUB", match: (d) => d.type === "epub" },
  { key: "notes", label: "Notes", match: (d) => d.type === "md" || d.type === "txt" },
];
const SORTS: { key: LibrarySort; label: string }[] = [
  { key: "recent", label: "Last read" },
  { key: "added", label: "Last added" },
  { key: "title", label: "Title" },
  { key: "author", label: "Author" },
];

const POLL_MS = 3000;
const time = (iso: string | null | undefined) => (iso ? Date.parse(iso) || 0 : 0);
const compare = (a: string, b: string) => a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" });
const authorOf = (d: NPDocument) => d.meta?.authors?.[0] ?? "";

const ORDER: Record<LibrarySort, (a: NPDocument, b: NPDocument) => number> = {
  recent: (a, b) => time(b.lastReadAt) - time(a.lastReadAt) || time(b.createdAt) - time(a.createdAt),
  added: (a, b) => time(b.createdAt) - time(a.createdAt),
  title: (a, b) => compare(a.title, b.title),
  // Without an author: after the others.
  author: (a, b) => Number(!authorOf(a)) - Number(!authorOf(b)) || compare(authorOf(a), authorOf(b)) || compare(a.title, b.title),
};

/** Every word that was typed is in the title, the subtitle or an author, accents aside. */
function matches(d: NPDocument, words: string[]): boolean {
  if (!words.length) return true;
  const hay = [d.title, d.subtitle ?? "", ...(d.meta?.authors ?? [])].join(" ").split(/\s+/).map(searchWord).join(" ");
  return words.every((w) => hay.includes(w));
}

export function LibraryView() {
  const ids = useId();
  const { docs, error } = useLibrary();
  const prefs = usePrefs();
  const uploads = useUploads();
  const phone = !useMedia("(min-width: 700px)");
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState<Filter>("all");
  const [saved, setSaved] = useState<Set<string>>(new Set());
  const [dialog, setDialog] = useState<{ kind: "rename" | "details" | "delete"; docs: NPDocument[] } | null>(null);
  /** Choosing several: the ids ticked so far. */
  const [chosen, setChosen] = useState<Set<string> | null>(null);
  const [dragging, setDragging] = useState(false);
  const fileInput = useRef<HTMLInputElement>(null);

  useEffect(() => {
    void ensureLibrary(2000);
    void savedIds().then(setSaved);
  }, []);
  usePreparing(docs);

  // Finished uploads join the list at once.
  useEffect(() => {
    const offDone = onUploadDone((doc, item) => {
      addDocument(doc);
      announce(`“${item.name}” added.`);
    });
    const offFail = onUploadFailed((item) => announce(`“${item.name}” wasn’t added. ${item.error ?? ""}`));
    return () => {
      offDone();
      offFail();
    };
  }, []);

  const add = useCallback((files: FileList | null) => {
    const list = files ? Array.from(files) : [];
    if (!list.length) return;
    const { accepted, rejected } = addFiles(list);
    if (accepted) {
      setQuery("");
      setFilter("all");
    }
    announce([accepted ? `Adding ${accepted} ${accepted === 1 ? "file" : "files"}.` : "", rejected ? `${rejected} can’t be read by NeuroPal.` : ""].filter(Boolean).join(" "));
  }, []);
  useFileDrop(add, setDragging);

  const visible = useMemo(() => {
    const words = searchQuery(query);
    const f = FILTERS.find((x) => x.key === filter) ?? FILTERS[0];
    return (docs ?? []).filter((d) => f.match(d) && matches(d, words)).sort(ORDER[prefs.librarySort]);
  }, [docs, query, filter, prefs.librarySort]);

  const act = useCallback(
    (doc: NPDocument, action: DocAction | "retry") => {
      const id = docId(doc);
      const say = (e: unknown) => announce(errorText(e), { assertive: true });
      if (action === "rename" || action === "details" || action === "delete") setDialog({ kind: action, docs: [doc] });
      else if (action === "retry") {
        patchDocument(id, { status: "pending", progress: 0, ingestError: undefined });
        reingestDocument(id).then(
          () => announce(`Preparing “${doc.title}” again.`),
          (e) => {
            say(e);
            void refreshLibrary();
          },
        );
      } else if (action === "finished") {
        const to = read(doc) >= 0.995 ? 0 : 1;
        patchDocument(id, { readingProgress: to });
        saveProgress(id, { progress: to, ...(to ? {} : { lastWordIndex: 0, lastPage: 0 }), at: new Date().toISOString() }).then(
          () => announce(to ? "Marked as finished." : "Marked as unread."),
          (e) => {
            patchDocument(id, { readingProgress: read(doc) });
            say(e);
          },
        );
      } else {
        const have = saved.has(id);
        (have ? removeSaved(id) : keepNow(doc)).then(
          () => {
            announce(have ? "Removed from this device." : "Saved. It opens without a connection now.");
            void savedIds().then(setSaved);
          },
          say,
        );
      }
    },
    [saved],
  );
  const choose = useCallback((id: string) => setChosen((was) => new Set(was?.has(id) ? [...was].filter((x) => x !== id) : [...(was ?? []), id])), []);

  const plain = !query.trim() && filter === "all" && !chosen;
  const current = plain && docs ? resumeDocument(docs) : null;
  const going = current && !docFacts(current, prefs.wordsPerMinute).finished ? current : null;
  const picked = visible.filter((d) => chosen?.has(docId(d)));
  const empty = docs !== null && docs.length === 0;

  return (
    <div className={styles.page}>
      <header className={styles.head}>
        <h1 className="np-title">Library</h1>
        <button type="button" className={empty ? "np-btn" : "np-btn np-btn--ghost"} onClick={() => fileInput.current?.click()}>
          <PlusIcon />
          Add
        </button>
        <input
          ref={fileInput}
          type="file"
          multiple
          hidden
          aria-label="Files to add"
          accept={ACCEPT_ATTR}
          onChange={(e) => {
            add(e.target.files);
            e.target.value = "";
          }}
        />
      </header>

      {empty ? null : (
        <div className={styles.tools}>
          <div className={styles.search} role="search">
            <SearchIcon />
            <input
              type="text"
              inputMode="search"
              enterKeyHint="search"
              autoComplete="off"
              aria-label="Search your library"
              placeholder="Title or author"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              onKeyDown={(e) => e.key === "Escape" && query && (e.preventDefault(), setQuery(""))}
            />
            {query ? (
              <button type="button" className="np-icon-btn" aria-label="Clear the search" onClick={() => setQuery("")}>
                <CloseIcon />
              </button>
            ) : null}
          </div>
          <label className={styles.pick}>
            <span className="np-sr-only">Show</span>
            <select className="np-input" value={filter} onChange={(e) => setFilter(e.target.value as Filter)}>
              {FILTERS.map((f) => (
                <option key={f.key} value={f.key}>
                  {f.label}
                </option>
              ))}
            </select>
          </label>
          <label className={styles.pick}>
            <span className="np-sr-only">Order</span>
            <select className="np-input" value={prefs.librarySort} onChange={(e) => setPrefs({ librarySort: e.target.value as LibrarySort })}>
              {SORTS.map((s) => (
                <option key={s.key} value={s.key}>
                  {s.label}
                </option>
              ))}
            </select>
          </label>
          <button
            type="button"
            className="np-icon-btn"
            aria-label={prefs.libraryView === "covers" ? "Show as a list" : "Show as covers"}
            title={prefs.libraryView === "covers" ? "Show as a list" : "Show as covers"}
            onClick={() => setPrefs({ libraryView: prefs.libraryView === "covers" ? "list" : "covers" })}
          >
            {prefs.libraryView === "covers" ? <ListIcon /> : <CoversIcon />}
          </button>
          {phone && !chosen ? (
            <MoreTools onSelect={() => setChosen(new Set())} />
          ) : (
            <button type="button" className="np-btn np-btn--quiet np-btn--small" aria-pressed={chosen !== null} onClick={() => setChosen(chosen ? null : new Set())}>
              {chosen ? "Done" : "Select"}
            </button>
          )}
        </div>
      )}

      {chosen ? (
        <div className={styles.several} role="group" aria-label="With the chosen documents">
          <p role="status">
            {picked.length} chosen
          </p>
          <button type="button" className="np-btn np-btn--ghost np-btn--small" aria-disabled={!picked.length || undefined} onClick={() => (picked.filter((d) => read(d) < 0.995).forEach((d) => act(d, "finished")), setChosen(null))}>
            <CheckIcon />
            Mark as finished
          </button>
          <button type="button" className="np-btn np-btn--ghost np-btn--small" aria-disabled={!picked.length || undefined} onClick={() => picked.length > 0 && setDialog({ kind: "delete", docs: picked })}>
            <TrashIcon />
            Delete
          </button>
        </div>
      ) : null}

      <UploadsPanel items={uploads} />
      {going ? <ContinueCard doc={going} wpm={prefs.wordsPerMinute} /> : null}

      {!docs && error ? (
        <div className={styles.message} role="alert">
          <p>{errorText(error)}</p>
          <button type="button" className="np-btn" onClick={() => void refreshLibrary()}>
            <RefreshIcon />
            Try again
          </button>
        </div>
      ) : null}
      {!docs && !error ? (
        <ul className={styles.docs} data-view="covers" aria-hidden="true">
          {Array.from({ length: 6 }, (_, i) => (
            <li key={i} className={styles.grey} />
          ))}
        </ul>
      ) : null}
      {empty ? (
        <div className={styles.message}>
          <p>Add a paper or a book, and read it or have it read to you. Files can be {ACCEPTED_WORDS}.</p>
        </div>
      ) : null}
      {docs && !empty && !visible.length ? (
        <div className={styles.message} role="status">
          <p>Nothing here fits that.</p>
          <button type="button" className="np-btn np-btn--ghost" onClick={() => (setQuery(""), setFilter("all"))}>
            Show everything
          </button>
        </div>
      ) : null}
      {visible.length ? (
        <>
          <h2 id={`${ids}-all`} className="np-sr-only">
            {plain ? "All documents" : visible.length === 1 ? "1 document" : `${visible.length} documents`}
          </h2>
          <ul className={styles.docs} data-view={prefs.libraryView} aria-labelledby={`${ids}-all`}>
            {visible.map((d) => (
              <DocItem key={docId(d)} doc={d} wpm={prefs.wordsPerMinute} view={prefs.libraryView} saved={saved.has(docId(d))} chosen={chosen ? chosen.has(docId(d)) : null} onChoose={choose} onAction={act} />
            ))}
          </ul>
        </>
      ) : null}

      {dragging ? (
        <div className={styles.drop} aria-hidden="true">
          <p className="np-title">Drop to add</p>
        </div>
      ) : null}

      <RenameDialog doc={dialog?.kind === "rename" ? dialog.docs[0] : null} onClose={() => setDialog(null)} />
      <DetailsDialog doc={dialog?.kind === "details" ? dialog.docs[0] : null} saved={dialog?.kind === "details" && saved.has(docId(dialog.docs[0]))} onClose={() => setDialog(null)} />
      <DeleteDialog
        docs={dialog?.kind === "delete" ? dialog.docs : null}
        onClose={() => setDialog(null)}
        onDone={() => {
          setDialog(null);
          setChosen(null);
        }}
      />
    </div>
  );
}

/** What has no room in the row on a phone. */
function MoreTools({ onSelect }: { onSelect: () => void }) {
  const panel = useRef<HTMLUListElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = usePopover(panel, trigger);
  useEffect(() => {
    if (open) panel.current?.querySelector("button")?.focus({ preventScroll: true });
  }, [open]);
  return (
    <div className={styles.toolsMore}>
      <button ref={trigger} type="button" className="np-icon-btn" aria-haspopup="true" aria-expanded={open} aria-label="More" onClick={() => setOpen(!open)}>
        <MoreIcon />
      </button>
      {open ? (
        <ul ref={panel} className={styles.menu}>
          <li>
            <button type="button" onClick={onSelect}>
              <CheckIcon />
              Select several
            </button>
          </li>
        </ul>
      ) : null}
    </div>
  );
}

/** Ask again while something is being prepared, and say when it is done. */
function usePreparing(docs: NPDocument[] | null) {
  const busy = docs?.some(isProcessing) ?? false;
  const before = useRef(new Map<string, string>());
  useEffect(() => {
    for (const d of docs ?? []) {
      const was = before.current.get(docId(d));
      if (was === "busy" && d.status === "ready") announce(`“${d.title}” is ready.`);
      if (was === "busy" && d.status === "failed") announce(`“${d.title}” couldn’t be prepared.`);
      before.current.set(docId(d), isProcessing(d) ? "busy" : String(d.status));
    }
  }, [docs]);
  useEffect(() => {
    if (!busy) return;
    let alive = true;
    let timer = 0;
    const again = () => {
      timer = window.setTimeout(async () => {
        // The next question waits for the last answer, however slow it is.
        if (!document.hidden) await refreshLibrary();
        if (alive) again();
      }, POLL_MS);
    };
    again();
    return () => {
      alive = false;
      window.clearTimeout(timer);
    };
  }, [busy]);
}

/** Files can be dropped anywhere on the page. */
function useFileDrop(add: (files: FileList | null) => void, setDragging: (on: boolean) => void) {
  useEffect(() => {
    let depth = 0;
    const files = (e: DragEvent) => Array.from(e.dataTransfer?.types ?? []).includes("Files");
    const on = (name: "dragenter" | "dragover" | "dragleave" | "drop", fn: (e: DragEvent) => void) => {
      const listener = (e: DragEvent) => {
        if (!files(e)) return;
        e.preventDefault();
        fn(e);
      };
      window.addEventListener(name, listener);
      return () => window.removeEventListener(name, listener);
    };
    const offs = [
      on("dragenter", () => {
        depth += 1;
        setDragging(true);
      }),
      on("dragover", (e) => {
        if (e.dataTransfer) e.dataTransfer.dropEffect = "copy";
      }),
      on("dragleave", () => {
        depth = Math.max(0, depth - 1);
        if (depth === 0) setDragging(false);
      }),
      on("drop", (e) => {
        depth = 0;
        setDragging(false);
        add(e.dataTransfer?.files ?? null);
      }),
    ];
    return () => offs.forEach((off) => off());
  }, [add, setDragging]);
}
