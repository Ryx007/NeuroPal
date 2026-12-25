import { useEffect, useState } from "react";
import { View } from "react-native";
import { useDispatch } from "react-redux";

import { askForAlarms } from "../../services/alarms";
import { addReminder } from "../../store/slices/remindersSlice";
import { when } from "../../utils/time";
import { Button, Choices, Field, T, Toggle } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";
import { TimeField } from "./TimeField";

// A reminder rings once: in a while, or at a time today or tomorrow.

const IN = [
  { value: 15, label: "In 15 min" },
  { value: 60, label: "In 1 h" },
  { value: 180, label: "In 3 h" },
  { value: "at", label: "At a time" },
];

const soon = () => {
  const d = new Date(Date.now() + 60 * 60000);
  return { hour: d.getHours(), minute: 0 };
};

// The next time the clock shows it: today if still ahead, else tomorrow.
function nextAt({ hour, minute }) {
  const d = new Date();
  d.setHours(hour, minute, 0, 0);
  if (d.getTime() <= Date.now()) d.setDate(d.getDate() + 1);
  return d.getTime();
}

export function ReminderEditor({ open, onClose }) {
  const dispatch = useDispatch();
  const [title, setTitle] = useState("");
  const [wait, setWait] = useState(60);
  const [time, setTime] = useState(soon);
  const [medicine, setMedicine] = useState(false);
  const [missing, setMissing] = useState(false);

  useEffect(() => {
    if (!open) return;
    setTitle("");
    setWait(60);
    setTime(soon());
    setMedicine(false);
    setMissing(false);
  }, [open]);

  const at = wait === "at" ? nextAt(time) : null;
  const save = async () => {
    if (!title.trim()) {
      setMissing(true);
      return;
    }
    const moment = at ?? Date.now() + wait * 60000;
    dispatch(addReminder({ id: `r-${moment.toString(36)}-${Math.random().toString(36).slice(2, 7)}`, title: title.trim(), at: moment, category: medicine ? "medication" : "reminder", done: false }));
    onClose();
    const rings = await askForAlarms();
    Toast.show({ type: "success", text1: `Reminder ${when(moment)}`, text2: rings ? undefined : "Alarms are off, so it only shows while NeuroPal is open." });
  };

  return (
    <Sheet open={open} onClose={onClose} title="New reminder" unsaved={Boolean(title.trim())} footer={<Button label="Save" onPress={save} />}>
      <View style={{ gap: 24 }}>
        <Field label="What" value={title} onChangeText={setTitle} maxLength={200} placeholder="Call the lab" error={missing && !title.trim() ? "Say what it is first." : null} />
        <Choices label="When" value={wait} options={IN} onChange={setWait} />
        {wait === "at" ? (
          <View style={{ gap: 6 }}>
            <TimeField label="Time" value={time} onChange={setTime} />
            <T as="note">{`Rings ${when(at)}.`}</T>
          </View>
        ) : null}
        <Toggle title="It’s medication" note="A stronger buzz, and the alarm never says the name." value={medicine} onChange={setMedicine} />
      </View>
    </Sheet>
  );
}
