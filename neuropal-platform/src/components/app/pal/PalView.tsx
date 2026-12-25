"use client";
// Pal: his face beside what he says, and five tools as one row of words. All
// but Talk work without a connection. The open tool is in the address
// (?tool=…), so that Home can lead straight to one; what was typed in one is
// still there after a look at another.
import { useSearchParams } from "next/navigation";
import { useAppearance } from "@/components/AppearanceProvider";
import { currentState, useDay } from "@/lib/neuropal/day";
import { normalizePal } from "@/lib/neuropal/look";
import { helloFor, moodFor, type PalTool } from "@/lib/neuropal/palLogic";
import { CheckIn } from "../common/CheckIn";
import { ROUTES } from "../common/appNav";
import { PalAvatar } from "../common/PalAvatar";
import { Tabs } from "../common/Tabs";
import { useNow } from "../common/useNow";
import { BreakdownPanel } from "./BreakdownPanel";
import { DumpPanel } from "./DumpPanel";
import { SitPanel } from "./SitPanel";
import { SuggestionCard } from "./SuggestionCard";
import { TalkPanel } from "./TalkPanel";
import styles from "./pal.module.css";

const TOOLS: { id: PalTool; label: string }[] = [
  { id: "now", label: "What now?" },
  { id: "breakdown", label: "Break it down" },
  { id: "dump", label: "Brain dump" },
  { id: "sit", label: "Sit with me" },
  { id: "talk", label: "Talk" },
];

export function PalView() {
  const asked = useSearchParams().get("tool");
  const tool = TOOLS.find((t) => t.id === asked)?.id ?? "now";
  const { appearance } = useAppearance();
  const pal = normalizePal(appearance.pal);
  const day = useDay();
  const now = new Date(useNow(30_000));
  const state = currentState(day, now);
  // The native History API keeps Next's router and useSearchParams in step.
  const open = (t: PalTool) => window.history.replaceState(null, "", `${ROUTES.pal}?tool=${t}`);

  return (
    <div className={styles.page}>
      <header className={styles.who}>
        <PalAvatar pal={pal} size={56} mood={moodFor(state)} />
        <div>
          <h1 className="np-title">{pal.name}</h1>
          <p>{helloFor(pal, state)}</p>
        </div>
      </header>
      <Tabs
        label={`What ${pal.name} can do`}
        look="pills"
        tabs={TOOLS}
        value={tool}
        onChange={open}
        className={styles.tool}
        panels={{
          now: (
            <>
              <CheckIn day={day} now={now} />
              <SuggestionCard pal={pal} day={day} />
            </>
          ),
          breakdown: <BreakdownPanel pal={pal} onSit={() => open("sit")} />,
          dump: <DumpPanel pal={pal} items={day.dump} />,
          sit: <SitPanel pal={pal} tasks={day.tasks} mood={moodFor(state)} />,
          talk: <TalkPanel pal={pal} day={day} />,
        }}
      />
    </div>
  );
}
