import { useEffect, useRef, useState } from "react";
import { View } from "react-native";
import { useDispatch, useStore } from "react-redux";

import { announce } from "../../services/announce";
import { CRISIS_REPLY, looksLikeCrisis } from "../../services/crisis";
import { requestBreakdown } from "../../services/palApi";
import { TASK_MAX_CHARS, localBreakdown } from "../../services/palAssistant";
import { addTask } from "../../store/slices/homeSlice";
import { CrisisAnswer } from "../calm/HelpLines";
import { Button, Field, IconButton, Rows, T } from "../primitives";
import { startSit } from "./sitControl";

// "Break it down": a big task in, a few tiny steps out. Without the server the
// steps come from the phone, and a line says so.

const FROM_PHONE = {
  mock: "Demo mode, so these steps come from this phone.",
  offline: "No connection, so these steps come from this phone.",
  limited: "Enough thinking for now, so these steps come from this phone.",
  error: "The server had trouble, so these steps come from this phone.",
  quick: "Quick steps from this phone.",
};
const SLOW_MS = 6000;
const count = (n) => `${n} small ${n === 1 ? "step" : "steps"}`;

export function BreakdownPanel({ pal, onSit }) {
  const dispatch = useDispatch();
  const store = useStore();
  const [task, setTask] = useState("");
  const [busy, setBusy] = useState(null); // null | "thinking" | "slow"
  const [result, setResult] = useState(null);
  const [added, setAdded] = useState({});
  const asked = useRef(0);

  useEffect(
    () => () => {
      asked.current += 1; // an answer after leaving is ignored
    },
    []
  );

  const show = (r) => {
    setBusy(null);
    setResult(r);
    setAdded({});
    announce(r.crisis ? r.reply : `${count(r.steps.length)}. ${r.steps.join(". ")}`);
  };
  const run = async () => {
    const text = task.trim();
    if (!text || busy) return;
    const mine = (asked.current += 1);
    setBusy("thinking");
    setResult(null);
    const slow = setTimeout(() => asked.current === mine && setBusy("slow"), SLOW_MS);
    const r = await requestBreakdown(text);
    clearTimeout(slow);
    if (asked.current === mine) show(r);
  };
  const quick = () => {
    asked.current += 1;
    show(looksLikeCrisis(task) ? { crisis: true, steps: [], reply: CRISIS_REPLY } : { steps: localBreakdown(task), source: "local", reason: "quick" });
  };

  return (
    <View style={{ gap: 24 }}>
      <View style={{ gap: 12 }}>
        <Field label="The task" value={task} onChangeText={setTask} onSubmitEditing={run} maxLength={TASK_MAX_CHARS} returnKeyType="go" placeholder="Write the intro of my thesis" />
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
          <Button label={busy ? "Thinking…" : "Break it down"} busy={Boolean(busy)} disabled={!task.trim()} onPress={run} />
          {busy === "slow" ? <Button kind="quiet" label="Quick steps now" onPress={quick} /> : null}
        </View>
      </View>
      {result?.crisis ? <CrisisAnswer reply={result.reply} /> : null}
      {result && !result.crisis ? (
        <View>
          <T as="section">{count(result.steps.length)}</T>
          {result.source === "local" && FROM_PHONE[result.reason] ? <T as="note">{FROM_PHONE[result.reason]}</T> : null}
          <Rows style={{ marginTop: 8 }}>
            {result.steps.map((step, i) => (
              <View key={`${i}-${step}`} style={{ flexDirection: "row", alignItems: "center", gap: 12, minHeight: 56, paddingVertical: 4 }}>
                <T as="note" style={{ minWidth: 18 }}>
                  {i + 1}
                </T>
                <T as="body" style={{ flex: 1 }}>
                  {step}
                </T>
                <IconButton
                  icon={added[i] ? "check" : "playlist-add"}
                  label={added[i] ? `“${step}” is on your minimum day` : `Put “${step}” on your minimum day`}
                  disabled={Boolean(added[i])}
                  onPress={() => {
                    dispatch(addTask(step));
                    setAdded((a) => ({ ...a, [i]: true }));
                    announce("On your minimum day.");
                  }}
                />
              </View>
            ))}
          </Rows>
          <Button
            kind="quiet"
            label="Do step 1 with me"
            accessibilityLabel={`Do step 1, ${result.steps[0]}, with ${pal.name} for 10 minutes`}
            onPress={() => {
              startSit(store, { minutes: 10, label: result.steps[0], pal });
              onSit();
            }}
            style={{ marginTop: 16 }}
          />
        </View>
      ) : null}
    </View>
  );
}
