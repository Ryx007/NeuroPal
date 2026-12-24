import { useEffect, useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { markReminderNotified, snoozeReminder, toggleReminderDone } from "../store/slices/remindersSlice";
import { when } from "../utils/time";
import { Button, T } from "./primitives";
import { Sheet } from "./Sheet";

// A reminder whose time has come, shown in the open app, wherever the person is.
// The phone's own alarm rings beside it; in a browser this is all there is.
const LOOK_MS = 5000;

export function ReminderPopup() {
  const dispatch = useDispatch();
  const items = useSelector((s) => s.reminders.items);
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const t = setInterval(() => setNow(Date.now()), LOOK_MS);
    return () => clearInterval(t);
  }, []);

  const due = items.find((r) => !r.done && !r.notifiedAt && r.at <= now) || null;
  const [shown, setShown] = useState(null); // keeps its words while it slides away
  if (due && due !== shown) setShown(due);
  if (!shown) return null;

  return (
    <Sheet open={Boolean(due)} onClose={() => dispatch(markReminderNotified(shown.id))} title={shown.title} width={420}>
      <T as="body" tone="dim">
        {when(shown.at)}
      </T>
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 20 }}>
        <Button
          label="Done"
          icon="check"
          onPress={() => {
            dispatch(markReminderNotified(shown.id));
            dispatch(toggleReminderDone(shown.id));
          }}
        />
        <Button kind="quiet" label="In 10 minutes" accessibilityLabel="Remind me again in 10 minutes" onPress={() => dispatch(snoozeReminder({ id: shown.id, minutes: 10 }))} />
      </View>
    </Sheet>
  );
}
