"use client";
// Pal's one suggestion for this moment (palLogic.ts), for his own page and
// for Home when no anchor lies ahead. "Something else" moves on; a new
// check-in starts the list over.
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { currentState, type DayData, type NervousState } from "@/lib/neuropal/day";
import { ensureLibrary, useLibrary } from "@/lib/neuropal/library";
import { palSay, type PalLook } from "@/lib/neuropal/look";
import { suggestionsFor, unfinishedReading, type PalTool, type Suggestion } from "@/lib/neuropal/palLogic";
import { startSit } from "@/lib/neuropal/palState";
import { announce } from "../common/announce";
import { readerHref, ROUTES } from "../common/appNav";
import { useNow } from "../common/useNow";

export interface NowSuggestion {
  suggestion: Suggestion;
  /** Done, for something that only had to be said ("Get a glass of water"). */
  done: boolean;
  /** What the button does, for those who don't see the rest. */
  what: string;
  act: () => void;
  other: () => void;
}

const WHAT = { dump: "open the brain dump", breakdown: "open Break it down" };

export function useSuggestion(pal: PalLook, day: DayData): NowSuggestion {
  const router = useRouter();
  const now = new Date(useNow(60_000));
  const { docs } = useLibrary();
  const state = currentState(day, now);
  const [cursor, setCursor] = useState<{ state: NervousState | null; index: number }>({ state, index: 0 });
  const [done, setDone] = useState<string | null>(null);
  useEffect(() => {
    void ensureLibrary();
  }, []);

  const list = suggestionsFor({ state, now, anchors: day.anchors, tasks: day.tasks, reading: unfinishedReading(docs ?? []), pal });
  const index = cursor.state === state ? cursor.index : 0;
  const suggestion = list[index % list.length];
  const a = suggestion.action;
  const tool = (t: PalTool) => router.push(`${ROUTES.pal}?tool=${t}`);

  return {
    suggestion,
    done: done === suggestion.id,
    what: a.type === "open" ? WHAT[a.tool] : a.type === "ack" ? "okay" : a.type === "sit" ? `start ${a.minutes} minutes with ${pal.name}` : `open the reader and start ${a.minutes} minutes with ${pal.name}`,
    act: () => {
      if (a.type === "open") return tool(a.tool);
      if (a.type === "ack") {
        setDone(suggestion.id);
        return announce(palSay(pal, "ack"));
      }
      startSit({ minutes: a.minutes, label: a.label, ...(a.type === "sit" ? { taskId: a.taskId ?? null, anchorId: a.anchorId ?? null } : {}) });
      announce(palSay(pal, "sitStart"));
      return a.type === "read" ? router.push(readerHref(a.docId)) : tool("sit");
    },
    other: () => {
      setDone(null);
      setCursor({ state, index: index + 1 });
    },
  };
}
