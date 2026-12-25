import { useEffect, useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector, useStore } from "react-redux";

import { SIT_LENGTHS } from "../../services/palAssistant";
import { toggleTask } from "../../store/slices/homeSlice";
import { saveSitNote, sitCheckIn, sitCleared } from "../../store/slices/palSlice";
import { palSay } from "../../theme/tokens";
import { Button, Field, Panel, Progress, T } from "../primitives";
import Toast from "../toast";
import { finishSit, joinFocus, leftLabel, startSit, stopSit } from "./sitControl";

// "Sit with me": quiet company for 10, 25 or 45 minutes. The clock is the focus
// timer (sitControl.js); Pal asks once at halfway and offers a note at the end.
export function SitPanel({ pal }) {
  const store = useStore();
  const sit = useSelector((s) => s.pal.sit);
  const focus = useSelector((s) => s.focus);
  const [now, setNow] = useState(() => Date.now());
  const running = Boolean((sit && !sit.endedAt) || focus.running);
  useEffect(() => {
    setNow(Date.now());
    if (!running) return undefined;
    const t = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(t);
  }, [running]);

  if (sit?.endedAt) return <Ended sit={sit} />;
  if (sit) return <Running sit={sit} pal={pal} now={now} store={store} />;
  return <Pick pal={pal} focus={focus} now={now} store={store} />;
}

function Pick({ pal, focus, now, store }) {
  const last = useSelector((s) => s.pal.sits[0]);
  const [label, setLabel] = useState("");
  const left = focus.running && focus.endsAt ? Math.max(1, Math.ceil((focus.endsAt - now) / 60000)) : 0;
  return (
    <View style={{ gap: 20 }}>
      <Field label="What are you working on?" value={label} onChangeText={setLabel} maxLength={120} placeholder="Optional" returnKeyType="done" />
      {left && focus.phase === "work" ? <Button label={`Sit with me for the ${left} min that are left`} onPress={() => joinFocus(store, { label, pal })} /> : null}
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
        {SIT_LENGTHS.map((m) => (
          <Button key={m} kind="quiet" label={`${m} min`} accessibilityLabel={`Sit with ${pal.name} for ${m} minutes`} onPress={() => startSit(store, { minutes: m, label, pal })} style={{ flexGrow: 1 }} />
        ))}
      </View>
      {last ? <T as="note">{`Last time: ${last.minutes} min${last.note ? `, ${last.note}` : ""}`}</T> : null}
    </View>
  );
}

function Running({ sit, pal, now, store }) {
  const dispatch = useDispatch();
  const [unsure, setUnsure] = useState(false);
  const left = leftLabel(sit, now);
  const done = Math.max(0, Math.min(1, (now - sit.startedAt) / Math.max(1, sit.endsAt - sit.startedAt)));
  return (
    <View style={{ gap: 20 }}>
      <View>
        {/* Not a live region: it would speak every minute. */}
        <T as="page" accessibilityRole="timer" accessibilityLabel={`${pal.name} is sitting with you, ${left}`}>
          {left}
        </T>
        <T as="body" tone="dim">
          {sit.label || "Just company. No task needed."}
        </T>
        <Progress value={done} style={{ marginTop: 12 }} />
      </View>
      {sit.checkIn === "asked" ? (
        <Panel>
          <T as="strong">{unsure ? "That’s okay. Stop here, or keep going?" : palSay(pal, "sitCheck")}</T>
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
            <Button label={unsure ? "Keep going" : "Still going"} onPress={() => dispatch(sitCheckIn(unsure ? "no" : "yes"))} />
            {unsure ? <Button kind="quiet" label="Stop here" onPress={() => stopSit(store)} /> : <Button kind="quiet" label="Not really" onPress={() => setUnsure(true)} />}
          </View>
        </Panel>
      ) : (
        <T as="body">{palSay(pal, "sitStart")}</T>
      )}
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
        <Button kind="quiet" icon="check" label="I’m done" onPress={() => finishSit(store)} />
        <Button kind="plain" label="Stop" accessibilityLabel="Stop early" onPress={() => stopSit(store)} />
      </View>
    </View>
  );
}

function Ended({ sit }) {
  const dispatch = useDispatch();
  const task = useSelector((s) => (sit.taskId ? s.home.tasks.find((t) => t.id === sit.taskId) : null));
  const [note, setNote] = useState("");
  const spent = Math.max(1, Math.round(((sit.endedAt || sit.endsAt) - sit.startedAt) / 60000));
  const minutes = `${spent} ${spent === 1 ? "minute" : "minutes"}`;
  return (
    <View style={{ gap: 20 }}>
      <T as="section">{sit.endReason === "time" ? `${minutes}${sit.label ? ` on ${sit.label}` : ""}` : `${minutes}. That counts.`}</T>
      {task && !task.done ? <Button kind="quiet" icon="check" label={`Tick off “${task.title}”`} onPress={() => dispatch(toggleTask(task.id))} /> : null}
      <Field label="What did you do?" value={note} onChangeText={setNote} maxLength={500} multiline placeholder="Optional" />
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
        <Button
          label={note.trim() ? "Save note" : "Close"}
          onPress={() => {
            dispatch(note.trim() ? saveSitNote(note) : sitCleared());
            if (note.trim()) Toast.show({ type: "success", text1: "Saved" });
          }}
        />
      </View>
    </View>
  );
}
