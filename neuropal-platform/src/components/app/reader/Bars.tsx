"use client";
// Everything that stands around the page: the bars (skim mode; always there,
// slim, on wide screens), the quiet line and the Listen button of reading
// mode, the listen bar, and the small chips that lead back.
import Link from "next/link";
import { useEffect, useRef, useState, type CSSProperties, type ReactNode, type Ref } from "react";
import { ROUTES } from "@/components/app/common/appNav";
import { ArrowLeftIcon, CloseIcon } from "@/components/app/common/icons";
import { useNow } from "@/components/app/common/useNow";
import { usePrefs } from "@/lib/neuropal/prefs";
import type { Book } from "@/lib/neuropal/reader/books";
import { nextStatus, offsetOf, pageLabelAt, positionAt, statusText, WORDS_PER_PAGE, type StatusMode } from "@/lib/neuropal/reader/core";
import type { PanelName } from "@/lib/neuropal/reader/reader";
import { setReaderSettings, useReaderSettings } from "@/lib/neuropal/reader/settings";
import { BookmarkIcon, ListenIcon, ListIcon, MoonIcon, MoreIcon, PauseGlyph, PlayGlyph, SearchIcon, SentenceBackIcon, SentenceNextIcon, SlidersIcon, TextSizeIcon } from "./icons";
import { placeText, useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

/** A button that opens and closes one of the panels. */
function PanelButton({ panel, label, keyName, children }: { panel: PanelName; label: string; keyName?: string; children: ReactNode }) {
  const r = useReader();
  const open = useReading((s) => s.panel === panel);
  const { shortcuts } = usePrefs();
  return (
    <button
      type="button"
      className="np-icon-btn"
      aria-label={label}
      title={keyName && shortcuts ? `${label} (${keyName})` : label}
      aria-expanded={open}
      aria-keyshortcuts={keyName && shortcuts ? keyName : undefined}
      onClick={() => r.toggle(panel)}
    >
      {children}
    </button>
  );
}

// ---- above ------------------------------------------------------------------------------

export function TopBar({ ref, titleId }: { ref?: Ref<HTMLElement>; titleId: string }) {
  const r = useReader();
  const title = useReading((s) => s.doc?.title ?? "");
  const reading = useReading((s) => s.book !== null && s.original === null);
  const marked = useReading(() => r.bookmarked);
  const { shortcuts } = usePrefs();
  return (
    <header ref={ref} className={styles.top}>
      <Link href={ROUTES.library} className="np-icon-btn" aria-label="Back to the library" title="Back to the library">
        <ArrowLeftIcon />
      </Link>
      <h1 id={titleId} className={styles.title} title={title}>
        {title}
      </h1>
      {reading ? (
        <>
          <PanelButton panel="search" label="Search in this document" keyName="/">
            <SearchIcon />
          </PanelButton>
          <PanelButton panel="display" label="Display options" keyName="D">
            <TextSizeIcon />
          </PanelButton>
          <button
            type="button"
            className={`np-icon-btn ${styles.plainPressed}`}
            aria-label="Bookmark"
            aria-pressed={marked}
            title={`${marked ? "Remove the bookmark" : "Bookmark this page"}${shortcuts ? " (B)" : ""}`}
            onClick={() => r.bookmark()}
          >
            <BookmarkIcon on={marked} />
          </button>
        </>
      ) : null}
      <PanelButton panel="more" label="More">
        <MoreIcon />
      </PanelButton>
    </header>
  );
}

// ---- the slider over the whole document -----------------------------------------------------

/** The start of the page `by` pages away. */
function pageAway(book: Book, position: number, by: number): number {
  const { timeline: t, pages } = book;
  const at = offsetOf(t, position);
  if (!pages.real) return positionAt(t, (Math.floor(at / WORDS_PER_PAGE) + by) * WORDS_PER_PAGE);
  let i = 0;
  while (i + 1 < pages.anchors.length && pages.anchors[i + 1].offset <= at) i += 1;
  return positionAt(t, pages.anchors[Math.min(pages.anchors.length - 1, Math.max(0, i + by))].offset);
}

const KEY_PAGES: Record<string, number> = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1, PageUp: 10, PageDown: -10 };

function PageSlider({ book }: { book: Book }) {
  const r = useReader();
  const t = book.timeline;
  const max = Math.max(1, t.total - 1);
  // A thousand steps are enough to see; a spoken word is none of them.
  const grain = Math.max(1, Math.floor(max / 1000));
  const here = useReading((s) => (offsetOf(t, s.position) >= max ? max : Math.floor(offsetOf(t, s.position) / grain) * grain));
  const back = useReading((s) => s.back);
  const page = useReading((s) => placeText(book, s.position));
  const [drag, setDrag] = useState<number | null>(null);
  const input = useRef<HTMLInputElement>(null);
  const value = drag ?? here;

  // Letting go is the browser's own "change" (React's onChange is every step).
  useEffect(() => {
    const el = input.current;
    if (!el) return;
    const go = () => {
      setDrag(null);
      r.go(positionAt(t, Number(el.value)));
    };
    el.addEventListener("change", go);
    return () => el.removeEventListener("change", go);
  }, [r, t]);

  const share = (offset: number) => offset / max;
  const dragged = drag === null ? null : positionAt(t, drag);
  return (
    <div className={styles.slider} style={{ "--at": share(value) } as CSSProperties}>
      {back !== null ? <span className={styles.sliderMark} style={{ "--at": share(offsetOf(t, back)) } as CSSProperties} aria-hidden="true" /> : null}
      <input
        ref={input}
        type="range"
        className="np-range"
        style={{ "--fill": share(value) } as CSSProperties}
        min={0}
        max={max}
        value={value}
        aria-label="Place in the document"
        aria-valuetext={dragged === null ? page : placeText(book, dragged)}
        onChange={(e) => setDrag(Number(e.target.value))}
        onKeyDown={(e) => {
          const by = KEY_PAGES[e.key];
          if (!by) return;
          e.preventDefault();
          r.go(pageAway(book, r.state.position, by));
        }}
      />
      {dragged !== null ? (
        <output className={styles.bubble}>
          {book.hasChapters ? <span className={styles.bubbleChapter}>{book.chapterTitle(dragged)}</span> : null}
          <span>Page {pageLabelAt(t, book.pages, dragged)}</span>
        </output>
      ) : null}
    </div>
  );
}

// ---- below -------------------------------------------------------------------------------------

/** Skim mode's panel: chapter and page, the slider, Contents, Listen. */
export function SkimPanel({ ref, book }: { ref?: Ref<HTMLDivElement>; book: Book }) {
  const chapter = useReading((s) => (book.hasChapters ? book.chapterTitle(s.position) : ""));
  const page = useReading((s) => `${pageLabelAt(book.timeline, book.pages, s.position)} of ${book.pages.last}`);
  const listening = useReading((s) => s.voice.on);
  return (
    <div ref={ref} className={styles.skimPanel}>
      <p className={styles.where}>
        <span className={styles.whereChapter}>{chapter}</span>
        <span>{page}</span>
      </p>
      <PageSlider book={book} />
      <div className={styles.skimRow}>
        <PanelButton panel="contents" label="Contents" keyName="T">
          <ListIcon />
        </PanelButton>
        <BackChip />
        {listening ? <ListenControls /> : <ListenButton />}
      </div>
    </div>
  );
}

/** The same in one slim row, for wide screens. */
export function WideBar({ book }: { book: Book }) {
  const listening = useReading((s) => s.voice.on);
  return (
    <div className={styles.wideBar}>
      <PanelButton panel="contents" label="Contents" keyName="T">
        <ListIcon />
      </PanelButton>
      <StatusButton book={book} />
      <PageSlider book={book} />
      <Chip />
      {listening ? <ListenControls /> : <ListenButton />}
    </div>
  );
}

/** Reading mode: one quiet line at the left, Listen at the right; the listen bar in their place while there is a voice. */
export function Zone({ ref, book }: { ref?: Ref<HTMLDivElement>; book: Book }) {
  const listening = useReading((s) => s.voice.on);
  return (
    <div ref={ref} className={styles.zone} data-listening={listening || undefined}>
      {listening ? null : <StatusButton book={book} />}
      <Chip />
      {listening ? <ListenControls /> : <ListenButton />}
    </div>
  );
}

const STATUS_WORDS: Record<StatusMode, string> = { page: "the page", chapter: "time left in the chapter", book: "time left in the book", percent: "the percentage", none: "nothing" };

export function StatusButton({ book }: { book: Book }) {
  const { status } = useReaderSettings();
  const { wordsPerMinute } = usePrefs();
  // No chapters: "left in chapter" would only repeat "left in book".
  const mode: StatusMode = status === "chapter" && !book.hasChapters ? "book" : status;
  const text = useReading((s) => statusText(book.timeline, book.pages, s.position, wordsPerMinute, mode));
  const full = useReading((s) => placeText(book, s.position));
  const following = nextStatus(mode);
  const next = following === "chapter" && !book.hasChapters ? nextStatus(following) : following;
  return (
    <button
      type="button"
      className={styles.status}
      aria-label={`${full}${text && mode !== "page" ? `. ${text}` : ""}. Show ${STATUS_WORDS[next]} instead`}
      onClick={() => setReaderSettings({ status: next })}
    >
      {text}
    </button>
  );
}

function ListenButton() {
  const r = useReader();
  const { shortcuts } = usePrefs();
  return (
    <button type="button" className={styles.listen} aria-label="Listen" title={shortcuts ? "Listen (Space)" : "Listen"} onClick={() => r.listen()}>
      <ListenIcon />
    </button>
  );
}

// ---- the listen bar --------------------------------------------------------------------------------

function ListenControls() {
  const r = useReader();
  const playing = useReading((s) => s.voice.playing || s.voice.loading);
  const message = useReading((s) => s.voice.message);
  const sleep = useReading((s) => s.voice.sleep);
  const open = useReading((s) => s.panel);
  const { wordsPerMinute } = usePrefs();
  const now = useNow(15_000);
  const left = sleep?.kind === "time" ? Math.max(1, Math.ceil((sleep.until - now) / 60000)) : 0;
  const sleepWords = !sleep ? "Sleep timer" : sleep.kind === "chapter" ? "Sleep timer: end of chapter" : `Sleep timer: ${left} minutes left`;
  return (
    <div className={styles.listenBar} role="group" aria-label="Read aloud">
      {message ? (
        <p className={styles.voiceNote} role="alert">
          {message}
        </p>
      ) : null}
      <button type="button" className="np-icon-btn" aria-label="Back a sentence" title="Back a sentence" onClick={() => r.sentence(-1)}>
        <SentenceBackIcon />
      </button>
      <button type="button" className={styles.play} aria-label={playing ? "Pause" : "Go on reading aloud"} title={playing ? "Pause" : "Go on"} onClick={() => r.toggleListen()}>
        {playing ? <PauseGlyph /> : <PlayGlyph />}
      </button>
      <button type="button" className="np-icon-btn" aria-label="Forward a sentence" title="Forward a sentence" onClick={() => r.sentence(1)}>
        <SentenceNextIcon />
      </button>
      <button type="button" className={styles.speed} aria-expanded={open === "speed"} aria-label={`Speed: ${wordsPerMinute} words/min`} title="Speed" onClick={() => r.toggle("speed")}>
        <b>{wordsPerMinute}</b>
        <span>words/min</span>
      </button>
      <button type="button" className={`np-icon-btn ${sleep ? styles.sleepOn : ""}`} aria-expanded={open === "sleep"} aria-label={sleepWords} title={sleepWords} onClick={() => r.toggle("sleep")}>
        <MoonIcon />
        {sleep ? <span aria-hidden="true">{sleep.kind === "chapter" ? "end" : left}</span> : null}
      </button>
      <PanelButton panel="voice" label="Voice options">
        <SlidersIcon />
      </PanelButton>
    </div>
  );
}

// ---- chips: ways back ---------------------------------------------------------------------------------

function BackChip() {
  const r = useReader();
  const label = useReading((s) => (s.back !== null && s.book ? pageLabelAt(s.book.timeline, s.book.pages, s.back) : null));
  if (label === null) return null;
  return (
    <span className={styles.chip}>
      <button type="button" className={styles.chipMain} onClick={() => r.goBack()}>
        Back to page {label}
      </button>
      <button type="button" className={styles.chipClose} aria-label={`Forget page ${label}`} onClick={() => r.dropBack()}>
        <CloseIcon />
      </button>
    </span>
  );
}

/** One at a time: the voice first, then the way back, then the offer of a recap. */
function Chip() {
  const r = useReader();
  const which = useReading((s) => (s.voice.away ? "voice" : s.back !== null ? "back" : s.offerRecap ? "recap" : null));
  if (which === "voice") {
    return (
      <span className={styles.chip}>
        <button type="button" className={styles.chipMain} onClick={() => r.backToVoice()}>
          Back to the voice
        </button>
      </span>
    );
  }
  if (which === "back") return <BackChip />;
  if (which === "recap") {
    return (
      <span className={styles.chip}>
        <button type="button" className={styles.chipMain} onClick={() => r.open("recap")}>
          Catch me up
        </button>
        <button type="button" className={styles.chipClose} aria-label="Not now" onClick={() => r.dismissRecap()}>
          <CloseIcon />
        </button>
      </span>
    );
  }
  return null;
}
