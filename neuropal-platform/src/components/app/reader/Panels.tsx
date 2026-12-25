"use client";
// What opens around the page. One thing at a time, shown the way the room
// allows: lists and tools stand beside the page from 840 px and come from
// below on a phone; menus and the voice's settings hang on their button from
// 700 px; a question of one line is a small dialog.
import { useEffect, useId, useRef, type ReactNode } from "react";
import { Dialog } from "@/components/app/common/Dialog";
import { CloseIcon } from "@/components/app/common/icons";
import { AskPanel } from "@/components/app/ask/AskPanel";
import type { Reader, PanelName } from "@/lib/neuropal/reader/reader";
import { ContentsPanel } from "./ContentsPanel";
import { DisplayPanel } from "./DisplayPanel";
import { SearchPanel } from "./SearchPanel";
import { AboutPanel, GoToPanel, MorePanel, NotePanel, RecapPanel, SleepPanel, SpeedPanel, VoicePanel } from "./SmallPanels";
import { StudyPanel } from "./study/StudyPanel";
import { ToastView } from "./Toast";
import { useReader, useReading } from "./useReader";
import styles from "./reader.module.css";

const TITLES: Record<PanelName, string> = {
  contents: "Contents",
  search: "Search in this document",
  display: "Display options",
  ask: "Ask about this document",
  study: "Study",
  recap: "Catch me up",
  about: "About this document",
  goto: "Go to page",
  more: "More",
  speed: "Speed",
  sleep: "Sleep timer",
  voice: "Voice",
  note: "Note",
};

const BESIDE = new Set<PanelName>(["contents", "search", "display", "ask", "study", "recap"]);
const HANGING = new Set<PanelName>(["more", "speed", "sleep", "voice"]);
/** These bring their own scrolling and a part that stays put. */
const TALL = new Set<PanelName>(["contents", "search", "ask", "study"]);

export type Way = "side" | "hang" | "sheet";
export const wayFor = (panel: PanelName, width: number): Way => (BESIDE.has(panel) ? (width >= 840 ? "side" : "sheet") : HANGING.has(panel) && width >= 700 ? "hang" : "sheet");

function content(panel: PanelName, way: Way, r: Reader): ReactNode {
  // Beside the page a choice leaves the list open; over it, it has to go.
  const leave = way === "side" ? () => undefined : () => r.close();
  switch (panel) {
    case "contents":
      return <ContentsPanel onGo={leave} />;
    case "search":
      return <SearchPanel onGo={leave} />;
    case "display":
      return <DisplayPanel />;
    case "ask":
      return <AskPanel onGo={leave} />;
    case "study":
      return <StudyPanel onGo={leave} />;
    case "recap":
      return <RecapPanel onGo={leave} />;
    case "about":
      return <AboutPanel />;
    case "goto":
      return <GoToPanel />;
    case "more":
      return <MorePanel />;
    case "speed":
      return <SpeedPanel />;
    case "sleep":
      return <SleepPanel />;
    case "voice":
      return <VoicePanel />;
    case "note":
      return <NotePanel />;
  }
}

/** Focus goes in when it opens, and back to where it came from when it closes. */
function useFocusVisit<T extends HTMLElement>() {
  const ref = useRef<T>(null);
  useEffect(() => {
    const el = ref.current;
    const from = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    (el?.querySelector<HTMLElement>("[data-autofocus]") ?? el?.querySelector<HTMLElement>("button, input, a[href]"))?.focus({ preventScroll: true });
    return () => {
      const now = document.activeElement;
      if (from?.isConnected && (!now || now === document.body || el?.contains(now))) from.focus({ preventScroll: true });
    };
  }, []);
  return ref;
}

export function SidePanel({ width }: { width: number }) {
  const r = useReader();
  const panel = useReading((s) => s.panel);
  return panel && wayFor(panel, width) === "side" ? <Side key={panel} panel={panel} r={r} /> : null;
}

function Side({ panel, r }: { panel: PanelName; r: Reader }) {
  const id = useId();
  const ref = useFocusVisit<HTMLElement>();
  return (
    <aside ref={ref} className={styles.side} aria-labelledby={id} data-tall={TALL.has(panel) || undefined}>
      <div className={styles.sideHead}>
        <h2 id={id} className="np-heading">
          {TITLES[panel]}
        </h2>
        <button type="button" className="np-icon-btn" aria-label={`Close ${TITLES[panel]}`} title="Close (Esc)" onClick={() => r.close()}>
          <CloseIcon />
        </button>
      </div>
      <div className={styles.sideBody}>{content(panel, "side", r)}</div>
    </aside>
  );
}

export function FloatingPanels({ width }: { width: number }) {
  const r = useReader();
  const id = useId();
  const panel = useReading((s) => s.panel);
  const way = panel ? wayFor(panel, width) : null;
  const sheet = way === "sheet" ? panel : null;
  return (
    <>
      {panel && way === "hang" ? <Hanging key={panel} panel={panel} r={r} /> : null}
      <Dialog open={sheet !== null} onClose={() => r.close()} title={sheet ? TITLES[sheet] : undefined} labelledBy={id} tall={sheet !== null && TALL.has(sheet)} clear={sheet === "display"}>
        {sheet ? content(sheet, "sheet", r) : null}
        <ToastView />
      </Dialog>
    </>
  );
}

function Hanging({ panel, r }: { panel: PanelName; r: Reader }) {
  const id = useId();
  const ref = useFocusVisit<HTMLDivElement>();
  useEffect(() => {
    const outside = (e: PointerEvent) => {
      const t = e.target as Element;
      // Its own button toggles it; don't close and open again.
      if (!ref.current?.contains(t) && !t.closest?.('[aria-expanded="true"]')) r.close();
    };
    // A press inside the page never reaches this window: losing the focus to it does.
    const toPage = () => window.setTimeout(() => document.activeElement instanceof HTMLIFrameElement && r.close(), 0);
    document.addEventListener("pointerdown", outside, true);
    window.addEventListener("blur", toPage);
    return () => {
      document.removeEventListener("pointerdown", outside, true);
      window.removeEventListener("blur", toPage);
    };
  }, [r, ref]);
  return (
    <div ref={ref} className={styles.hanging} data-from={panel === "more" ? "top" : "bottom"} role="dialog" aria-labelledby={id}>
      <h2 id={id} className={panel === "more" ? "np-sr-only" : "np-heading"}>
        {TITLES[panel]}
      </h2>
      {content(panel, "hang", r)}
    </div>
  );
}
