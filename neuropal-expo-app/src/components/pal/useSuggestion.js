import { useMemo, useState } from "react";
import { useSelector, useStore } from "react-redux";

import { announce } from "../../services/announce";
import { suggestionsFor, unfinishedReading } from "../../services/palAssistant";
import { checkinToday } from "../../services/today";
import { palSay } from "../../theme/tokens";
import { openCalm } from "../calm/calm";
import { startSit } from "./sitControl";

// "What now?": one next step for this moment, and what doing it means. Shown on
// Pal's page and on Home when no anchor is left. `onOpen(tool)` opens one of
// Pal's tools (another page unless Pal's own page handles it).
export function useSuggestion({ now, navigation, onOpen }) {
  const store = useStore();
  const pal = useSelector((s) => s.look.pal);
  const anchors = useSelector((s) => s.home.anchors);
  const tasks = useSelector((s) => s.home.tasks);
  const checkins = useSelector((s) => s.home.checkins);
  const docs = useSelector((s) => s.library.docs);
  const [index, setIndex] = useState(0);
  const [accepted, setAccepted] = useState(null); // an "okay, go for it" that needs no page

  const state = checkinToday(checkins, now)?.state;
  const reading = useMemo(() => unfinishedReading(docs), [docs]);
  const list = useMemo(() => suggestionsFor({ state, now, anchors, tasks, reading, pal }), [state, now, anchors, tasks, reading, pal]);
  const suggestion = list[index % list.length] || null;
  const open = onOpen || ((tool) => navigation.navigate("Pal", { tool }));

  const doIt = () => {
    const a = suggestion.action;
    if (a.type === "calm") openCalm();
    else if (a.type === "open") open(a.section);
    else if (a.type === "sit") {
      startSit(store, { minutes: a.minutes, label: a.label, taskId: a.taskId, anchorId: a.anchorId, pal });
      open("sit");
    } else if (a.type === "read") {
      startSit(store, { minutes: a.minutes, label: a.label, pal });
      navigation.navigate("Reader", { id: a.docId });
    } else {
      setAccepted(suggestion.id);
      announce(palSay(pal, "ack"));
    }
  };
  return {
    state,
    suggestion,
    accepted: suggestion && accepted === suggestion.id,
    doIt,
    more: () => {
      setAccepted(null);
      setIndex((i) => i + 1);
    },
  };
}
