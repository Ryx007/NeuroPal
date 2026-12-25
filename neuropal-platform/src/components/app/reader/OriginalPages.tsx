"use client";
// The document's own pages, as pictures: one at a time, swiped or turned like
// the text, with pinch, double tap and buttons to look closer. Only the page
// in view and its neighbours exist: every picture costs the server a
// rendering. Looking at them never moves the reading place.
import { useCallback, useEffect, useRef, useState, type PointerEvent as Press } from "react";
import { ArrowLeftIcon, ArrowRightIcon, RefreshIcon } from "@/components/app/common/icons";
import { ListenIcon, TextLinesIcon, ZoomInIcon, ZoomOutIcon } from "./icons";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

const MAX_ZOOM = 5;

export function OriginalPages() {
  const n = useReading((s) => s.original);
  return n === null ? null : <Pages n={n} />;
}

function Pages({ n }: { n: number }) {
  const r = useReader();
  const total = r.originals;
  const [zoom, setZoom] = useState(1);
  const [pull, setPull] = useState(0);
  const box = useRef<HTMLDivElement>(null);
  const fingers = useRef(new Map<number, { x: number; y: number }>());
  const hold = useRef<{ x: number; y: number; dx: number; pinch: { from: number; zoom: number } | null } | null>(null);
  const tapped = useRef({ at: 0, x: 0, y: 0 });
  const here = useReading((s) => (s.book ? s.position : 0));

  // Zoom around a point: what is under the finger stays there.
  const zoomAt = useCallback((to: number, x?: number, y?: number) => {
    const el = box.current;
    if (!el) return;
    const next = Math.min(MAX_ZOOM, Math.max(1, to));
    const rect = el.getBoundingClientRect();
    const px = (x ?? rect.left + rect.width / 2) - rect.left;
    const py = (y ?? rect.top + rect.height / 2) - rect.top;
    setZoom((was) => {
      const k = next / was;
      const left = (el.scrollLeft + px) * k - px;
      const top = (el.scrollTop + py) * k - py;
      requestAnimationFrame(() => el.scrollTo({ left, top, behavior: "instant" }));
      return next;
    });
  }, []);

  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const wheel = (e: WheelEvent) => {
      if (!e.ctrlKey) return;
      e.preventDefault();
      zoomAt(Number(el.dataset.zoom) * Math.exp(-e.deltaY / 200), e.clientX, e.clientY);
    };
    el.addEventListener("wheel", wheel, { passive: false });
    return () => el.removeEventListener("wheel", wheel);
  }, [zoomAt]);

  const down = (e: Press<HTMLDivElement>) => {
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const list = [...fingers.current.values()];
    if (list.length === 2) hold.current = { x: 0, y: 0, dx: 0, pinch: { from: Math.hypot(list[0].x - list[1].x, list[0].y - list[1].y) || 1, zoom } };
    else if (list.length === 1) hold.current = { x: e.clientX, y: e.clientY, dx: 0, pinch: null };
  };
  const move = (e: Press<HTMLDivElement>) => {
    if (!fingers.current.has(e.pointerId) || !hold.current) return;
    fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
    const list = [...fingers.current.values()];
    if (hold.current.pinch && list.length === 2) {
      const d = Math.hypot(list[0].x - list[1].x, list[0].y - list[1].y);
      zoomAt((hold.current.pinch.zoom * d) / hold.current.pinch.from, (list[0].x + list[1].x) / 2, (list[0].y + list[1].y) / 2);
    } else if (zoom === 1 && e.pointerType !== "mouse") {
      const dx = e.clientX - hold.current.x;
      if (Math.abs(dx) > 9 && Math.abs(dx) > Math.abs(e.clientY - hold.current.y)) {
        hold.current.dx = dx;
        setPull(dx);
      }
    }
  };
  const up = (e: Press<HTMLDivElement>) => {
    fingers.current.delete(e.pointerId);
    const h = hold.current;
    if (fingers.current.size) return;
    hold.current = null;
    setPull(0);
    if (!h || h.pinch || e.type !== "pointerup") return;
    if (Math.abs(h.dx) > 60) {
      r.showOriginal(n + (h.dx < 0 ? 1 : -1));
      return;
    }
    if (Math.hypot(e.clientX - h.x, e.clientY - h.y) > 8) return;
    const t = performance.now();
    if (t - tapped.current.at < 320 && Math.hypot(e.clientX - tapped.current.x, e.clientY - tapped.current.y) < 30) {
      tapped.current.at = 0;
      zoomAt(zoom > 1 ? 1 : 2.5, e.clientX, e.clientY);
    } else tapped.current = { at: t, x: e.clientX, y: e.clientY };
  };

  return (
    <div className={styles.original}>
      <div
        ref={box}
        className={styles.originalBox}
        data-zoom={zoom}
        // Zoomed in, the browser scrolls the picture; else a finger turns the page.
        style={{ touchAction: zoom > 1 ? "pan-x pan-y" : "none" }}
        onPointerDown={down}
        onPointerMove={move}
        onPointerUp={up}
        onPointerCancel={up}
      >
        {[n - 1, n, n + 1]
          .filter((k) => k >= 1 && k <= total)
          .map((k) => (
            <PagePicture key={k} n={k} total={total} at={k - n} zoom={k === n ? zoom : 1} pull={pull} />
          ))}
      </div>
      <div className={styles.originalBar}>
        <button type="button" className="np-icon-btn" aria-label="Previous page" aria-disabled={n <= 1 || undefined} onClick={() => (setZoom(1), r.showOriginal(n - 1))}>
          <ArrowLeftIcon />
        </button>
        <p className={styles.originalPage}>
          Page {n} of {total}
        </p>
        <button type="button" className="np-icon-btn" aria-label="Next page" aria-disabled={n >= total || undefined} onClick={() => (setZoom(1), r.showOriginal(n + 1))}>
          <ArrowRightIcon />
        </button>
        <button type="button" className="np-icon-btn" aria-label="Smaller" aria-disabled={zoom <= 1 || undefined} onClick={() => zoomAt(zoom / 1.5)}>
          <ZoomOutIcon />
        </button>
        <button type="button" className="np-icon-btn" aria-label="Larger" aria-disabled={zoom >= MAX_ZOOM || undefined} onClick={() => zoomAt(zoom * 1.5)}>
          <ZoomInIcon />
        </button>
        <BackToText n={n} here={here} />
        <button type="button" className={styles.listen} aria-label="Listen from this page" title="Listen" onClick={() => r.listen()}>
          <ListenIcon />
        </button>
      </div>
    </div>
  );
}

/** Back to the text where it was left; on another page, also a way to read on from there. */
function BackToText({ n, here }: { n: number; here: number }) {
  const r = useReader();
  const other = r.state.book !== null && here >= 0 && !r.isOnOriginal(n);
  return (
    <>
      {other ? (
        <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={() => r.readOriginal()}>
          Read from page {n}
        </button>
      ) : null}
      {r.state.book ? (
        <button type="button" className="np-btn np-btn--ghost np-btn--small" onClick={() => r.hideOriginal()}>
          <TextLinesIcon />
          Flowing text
        </button>
      ) : null}
    </>
  );
}

function PagePicture({ n, total, at, zoom, pull }: { n: number; total: number; at: number; zoom: number; pull: number }) {
  const r = useReader();
  const [src, setSrc] = useState<string | null>(null);
  const [state, setState] = useState<"loading" | "ok" | "failed">("loading");
  const tries = useRef(0);
  const timer = useRef(0);

  const load = useCallback(
    (fresh: boolean) => {
      r.originalUrl(n, fresh).then(
        // (a new address each time, or the browser remembers the failure)
        (url) => setSrc(tries.current ? `${url}${url.includes("?") ? "&" : "?"}try=${tries.current}` : url),
        () => setState("failed"),
      );
    },
    [r, n],
  );
  useEffect(() => {
    // The page in view first, its neighbours when it has had a head start.
    timer.current = window.setTimeout(() => load(false), at === 0 ? 0 : 400);
    return () => window.clearTimeout(timer.current);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- `at` only decides the first wait
  }, [load]);

  const failed = () => {
    tries.current += 1;
    // Busy (503), or the ticket ran out: again in a moment, with a new one.
    if (tries.current <= 3) timer.current = window.setTimeout(() => load(true), 1200 * tries.current);
    else setState("failed");
  };
  return (
    <div className={styles.picture} aria-hidden={at !== 0 || undefined} data-current={at === 0 || undefined} style={at === 0 ? { width: `${zoom * 100}%`, height: `${zoom * 100}%`, transform: pull ? `translateX(${pull}px)` : undefined } : { transform: `translateX(calc(${at * 100}% + ${pull}px))` }}>
      {src && state !== "failed" ? (
        // eslint-disable-next-line @next/next/no-img-element -- a page of the person's own document, from their server
        <img src={src} alt={`Page ${n} of ${total}`} draggable={false} data-ok={state === "ok" || undefined} onLoad={() => setState("ok")} onError={failed} />
      ) : null}
      {state === "failed" ? (
        <div className={styles.pictureProblem}>
          <p>This page couldn’t be loaded.</p>
          <button
            type="button"
            className="np-btn np-btn--ghost"
            onClick={() => {
              tries.current = 1;
              setState("loading");
              load(true);
            }}
          >
            <RefreshIcon />
            Try again
          </button>
        </div>
      ) : null}
    </div>
  );
}
