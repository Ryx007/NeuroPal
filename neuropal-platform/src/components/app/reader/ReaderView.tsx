"use client";
// /app/read/?doc=<id>[&ask=1][&listen=1]: the reader, over the whole window.
import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useEffect, useId, useLayoutEffect, useRef, useState, type CSSProperties } from "react";
import { CALM_EVENT, goChord, ROUTES } from "@/components/app/common/appNav";
import { ArrowLeftIcon, ArrowRightIcon } from "@/components/app/common/icons";
import { useAppearance } from "@/components/AppearanceProvider";
import { prefsStore } from "@/lib/neuropal/prefs";
import { percent } from "@/lib/neuropal/reader/format";
import { warmColor } from "@/lib/neuropal/reader/core";
import { Reader } from "@/lib/neuropal/reader/reader";
import { pageLook, useReaderSettings } from "@/lib/neuropal/reader/settings";
import { PROCESSING, type DocumentStatus } from "@/lib/neuropal/types";
import { useMedia } from "@/lib/store";
import { SkimPanel, TopBar, WideBar, Zone } from "./Bars";
import { OriginalPages } from "./OriginalPages";
import { FloatingPanels, SidePanel } from "./Panels";
import { SelectionBar } from "./SelectionBar";
import { EndPage, Opening, Preparing, ProblemView } from "./States";
import { ToastView } from "./Toast";
import { ReaderContext, useReader, useReading, useSize } from "./useReader";
import styles from "./reader.module.css";

export function ReaderView() {
  const params = useSearchParams();
  const id = params.get("doc");
  if (!id) {
    return (
      <section className={styles.alone}>
        <h1 className="np-title">No document is open</h1>
        <Link href={ROUTES.library} className="np-btn">
          Open the library
        </Link>
      </section>
    );
  }
  return <OneDocument key={id} id={id} ask={params.get("ask") === "1"} listen={params.get("listen") === "1"} />;
}

function OneDocument({ id, ask, listen }: { id: string; ask: boolean; listen: boolean }) {
  const [reader] = useState(() => new Reader(id, { ask, listen }));
  useEffect(() => {
    reader.start();
    return () => reader.stop();
  }, [reader]);
  return (
    <ReaderContext value={reader}>
      <Screen />
    </ReaderContext>
  );
}

/** Below this height the bars are one slim row and nothing is spent on air. */
const LOW = 480;

function Screen() {
  const r = useReader();
  const titleId = useId();
  const { appearance, palette, reducedMotion } = useAppearance();
  const settings = useReaderSettings();
  const still = reducedMotion || (appearance.skin === "signal" && appearance.signal.motion === "Still");
  const root = useRef<HTMLDivElement>(null);
  const { width, height } = useSize(root);
  const mouse = useMedia("(hover: hover) and (pointer: fine)");
  const wide = width >= 1024 && height >= LOW && mouse;

  const phase = useReading((s) => s.phase);
  const book = useReading((s) => s.book);
  const skim = useReading((s) => s.skim);
  const bars = useReading((s) => s.bars);
  const original = useReading((s) => s.original !== null);
  const title = useReading((s) => s.doc?.title ?? "");
  // No page: the bars are the only way anywhere, so they stay.
  const slim = wide && (bars || phase !== "open");
  const top = slim || skim || original || phase !== "open";

  useEffect(() => r.setLook(palette, appearance.skin, still), [r, palette, appearance.skin, still]);
  useEffect(() => r.setWide(wide), [r, wide]);
  useDocumentTitle(title);
  useKeys(r);
  useEffect(() => {
    const quiet = () => r.pause();
    window.addEventListener(CALM_EVENT, quiet);
    return () => window.removeEventListener(CALM_EVENT, quiet);
  }, [r]);

  const look = pageLook(settings, palette, { fontFamily: null, reduceMotion: still, now: new Date() });
  const page = {
    "--page": warmColor(look.colours.background, look.warmth),
    "--page-text": warmColor(look.colours.text, look.warmth),
    "--page-dim": warmColor(look.colours.dim, look.warmth),
  } as CSSProperties;

  return (
    <div ref={root} className={styles.reader} data-wide={slim || undefined} data-skim={skim || undefined} data-low={(height > 0 && height < LOW) || undefined} data-still={still || undefined} style={page}>
      {top ? <MeasuredTop titleId={titleId} /> : <h1 className="np-sr-only">{title}</h1>}
      <div className={styles.middle}>
        <Stage slim={slim} wide={wide} low={height < LOW} />
        <SidePanel width={width} />
      </div>
      {book && slim && !original ? <WideBar book={book} /> : null}
      <FloatingPanels width={width} />
      <Toasts width={width} />
    </div>
  );
}

/** The page and what lies on it. */
function Stage({ slim, wide, low }: { slim: boolean; wide: boolean; low: boolean }) {
  const r = useReader();
  const phase = useReading((s) => s.phase);
  const book = useReading((s) => s.book);
  const skim = useReading((s) => s.skim);
  const original = useReading((s) => s.original !== null);
  const finished = useReading((s) => s.finished);
  const stage = useRef<HTMLDivElement>(null);
  const page = useRef<HTMLDivElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const air = useRef<HTMLDivElement>(null);
  const { width, height } = useSize(stage);

  useEffect(() => (page.current ? r.mount(page.current) : undefined), [r]);

  // The text is laid out above whatever stands at the bottom: never under it.
  const zoned = !slim && !!book;
  useLayoutEffect(() => {
    const measure = () => r.setInsets(air.current?.offsetHeight ?? 24, zone.current?.offsetHeight ?? (low ? 12 : 28));
    measure();
    const ro = new ResizeObserver(measure);
    for (const el of [zone.current, air.current]) if (el) ro.observe(el);
    return () => ro.disconnect();
  }, [r, zoned, low]);

  useLayoutEffect(() => {
    if (!skim) return;
    const bar = document.querySelector<HTMLElement>("[data-reader-top]");
    const measure = () => r.setSkimBars((bar?.offsetHeight ?? 56) + 12, (panel.current?.offsetHeight ?? 150) + 12);
    measure();
    const ro = new ResizeObserver(measure);
    for (const el of [bar, panel.current]) if (el) ro.observe(el);
    return () => ro.disconnect();
  }, [r, skim]);

  const covered = original || finished || phase !== "open";
  return (
    <div ref={stage} className={styles.stage}>
      {zoned && !skim && !covered ? (
        <button type="button" className={styles.showControls} onClick={() => r.toggleBars()}>
          Show controls
        </button>
      ) : null}
      {book && !covered ? <TurnButton dir={-1} hover={wide} /> : null}
      <div ref={air} className={styles.air} aria-hidden="true" />
      <div ref={page} className={styles.page} inert={covered} data-covered={covered || undefined} />
      {book && !covered ? <TurnButton dir={1} hover={wide} /> : null}
      <SelectionBar width={width} height={height} />
      {phase === "opening" ? <Opening /> : phase === "preparing" && !original ? <Preparing /> : phase === "problem" && !original ? <ProblemView /> : null}
      <EndPage />
      <OriginalPages />
      <PreparingLine />
      <PinchSize />
      {/* Under the skim panel it keeps its room (the page behind isn't laid out again) and rests. */}
      {zoned && !original && !finished ? (
        <div inert={skim || undefined} data-hidden={skim || undefined} className={styles.zoneSlot}>
          <Zone ref={zone} book={book} />
        </div>
      ) : null}
      {skim && book ? <SkimPanel ref={panel} book={book} /> : null}
    </div>
  );
}

function MeasuredTop({ titleId }: { titleId: string }) {
  return (
    <div data-reader-top className={styles.topSlot}>
      <TopBar titleId={titleId} />
    </div>
  );
}

function TurnButton({ dir, hover }: { dir: 1 | -1; hover: boolean }) {
  const r = useReader();
  const end = useReading((s) => (dir < 0 ? s.atStart : false));
  const rtl = useReading((s) => s.book?.rtl ?? false);
  const left = (dir < 0) !== rtl;
  return (
    <button type="button" className={styles.turn} data-side={left ? "left" : "right"} data-hover={hover || undefined} aria-label={dir < 0 ? "Previous page" : "Next page"} aria-disabled={end || undefined} onClick={() => !end && r.turn(dir)}>
      {left ? <ArrowLeftIcon /> : <ArrowRightIcon />}
    </button>
  );
}

/** The document is read while the server still works on it. */
function PreparingLine() {
  const doc = useReading((s) => (s.phase === "open" ? s.doc : null));
  if (!doc || !PROCESSING.includes(doc.status as DocumentStatus)) return null;
  return (
    <p className={styles.preparing} role="status">
      Preparing: {percent(doc.progress ?? 0)}
    </p>
  );
}

function PinchSize() {
  const size = useReading((s) => s.pinching);
  return size === null ? null : (
    <p className={styles.pinch} aria-hidden="true">
      {size}
    </p>
  );
}

/** Over the page; inside the open sheet it is the sheet that shows it. */
function Toasts({ width }: { width: number }) {
  const sheet = useReading((s) => s.panel !== null && !(width >= 840));
  return sheet ? null : <ToastView />;
}

function useDocumentTitle(title: string) {
  useEffect(() => {
    if (!title) return;
    const before = document.title;
    document.title = `${title} · NeuroPal`;
    return () => {
      document.title = before;
    };
  }, [title]);
}

const OWN_KEYS = 'input, textarea, select, [contenteditable="true"], [role="tab"], [role="slider"]';

/** The reader's keys (docs/READER-UX.md §4). Those pressed inside the page come through here too: reader.ts hands them to the window. */
function useKeys(r: Reader) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
      // A dialog has its own Escape.
      if (document.querySelector("dialog[open]")) return;
      const t = e.target instanceof Element ? e.target : null;
      if (e.key !== "Escape") {
        if (t?.closest(OWN_KEYS)) return;
        // A focused button or link keeps Space and Enter; a panel scrolls with the keys that go up and down.
        if ((e.key === " " || e.key === "Enter") && t?.closest("button, a[href], summary")) return;
        if (/^(ArrowUp|ArrowDown|Page|Home|End)/.test(e.key) && t?.closest(`aside, .${CSS.escape(styles.hanging)}`)) return;
        if (e.key.length === 1 && (e.repeat || !prefsStore.get().shortcuts || performance.now() < goChord.until)) return;
      }
      if (r.key(e.key, e.shiftKey)) e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [r]);
}
