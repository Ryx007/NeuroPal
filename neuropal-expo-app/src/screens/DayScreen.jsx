import { useMemo, useState } from "react";
import { Linking, Platform, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { AlarmLine } from "../components/home/Tiles";
import { AnchorEditor } from "../components/planner/AnchorEditor";
import { ReminderEditor } from "../components/planner/ReminderEditor";
import { Button, Empty, Field, IconButton, Rows, Section, T, Tick } from "../components/primitives";
import { Screen } from "../components/Screen";
import { Sheet } from "../components/Sheet";
import Toast, { undoToast } from "../components/toast";
import { useMinute } from "../hooks/useMinute";
import { addToDeviceCalendar } from "../services/calendar";
import { minutesTo, whenAnchor } from "../services/today";
import { TEXT_MAX, addTodo, clearDoneTodos, removeTodo, restoreDayItem, setAnchorStatus, toggleTodo } from "../store/slices/homeSlice";
import { addReminder, removeReminder, toggleReminderDone } from "../store/slices/remindersSlice";
import { useLayout } from "../theme/layout";
import { clock, when } from "../utils/time";

// Everything with a time or a tick: the day's anchors, one-off reminders, and
// the running to-do list.
export function DayScreen() {
  const { phone, desktop } = useLayout();
  const now = useMinute();
  if (phone) {
    return (
      <Screen title="Your day" back>
        <Anchors now={now} />
        <Reminders now={now} />
        <Todos />
      </Screen>
    );
  }
  return (
    <Screen title="Your day" back width={desktop ? 1200 : 960}>
      <View style={{ flexDirection: "row", gap: desktop ? 64 : 40 }}>
        <View style={{ flex: 1 }}>
          <Anchors now={now} />
        </View>
        <View style={{ flex: 1 }}>
          <Todos />
          <Reminders now={now} />
        </View>
      </View>
    </Screen>
  );
}

// One line with a tick, what it is, and what can be done with it.
function Line({ checked, onTick, title, note, children }) {
  const { big } = useLayout();
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 4, minHeight: 56, paddingVertical: 4 }}>
      <Tick checked={checked} label={note ? `${title}, ${note}` : title} onPress={onTick} />
      <View style={{ flex: 1, flexDirection: big ? "column" : "row", alignItems: big ? "flex-start" : "center" }}>
        <View style={{ flexGrow: 1, flexShrink: 1 }}>
          <T as="body" tone={checked ? "dim" : undefined} style={checked ? { textDecorationLine: "line-through" } : null}>
            {title}
          </T>
          {note ? <T as="note">{note}</T> : null}
        </View>
        <View style={{ flexDirection: "row" }}>{children}</View>
      </View>
    </View>
  );
}

function Anchors({ now }) {
  const dispatch = useDispatch();
  const anchors = useSelector((s) => s.home.anchors);
  const [editing, setEditing] = useState(null);
  return (
    <Section title="Anchors" action={{ label: "Add", accessibilityLabel: "Add an anchor", onPress: () => setEditing({}) }}>
      {anchors.length ? (
        <>
          <AlarmLine />
          <Rows>
            {anchors.map((a) => {
              const done = a.status === "done";
              const minutes = minutesTo(a, now);
              const note = `${clock(a.time)}${done ? "" : `, ${whenAnchor(minutes)}`}${a.location ? ", and at its place" : ""}`;
              return (
                <Line key={a.id} checked={done} title={a.title} note={note} onTick={() => dispatch(setAnchorStatus({ id: a.id, status: done ? "upcoming" : "done" }))}>
                  <IconButton icon="edit" size={20} label={`Edit ${a.title}`} onPress={() => setEditing({ anchor: a })} />
                </Line>
              );
            })}
          </Rows>
        </>
      ) : (
        <Empty action={{ label: "Add an anchor", kind: "quiet", onPress: () => setEditing({}) }}>Set times that hold the day together: meds, lunch, a walk.</Empty>
      )}
      <AnchorEditor open={Boolean(editing)} anchor={editing?.anchor} onClose={() => setEditing(null)} />
    </Section>
  );
}

function Reminders({ now }) {
  const dispatch = useDispatch();
  const items = useSelector((s) => s.reminders.items);
  const [adding, setAdding] = useState(false);
  const [calendarFor, setCalendarFor] = useState(null);
  // Ones that are over and ticked off leave by themselves after a day.
  const shown = useMemo(() => items.filter((r) => !r.done || r.at > now.getTime() - 24 * 60 * 60 * 1000), [items, now]);
  const remove = (r) => {
    dispatch(removeReminder(r.id));
    undoToast(`“${r.title}” deleted`, () => dispatch(addReminder(r)));
  };
  return (
    <Section title="Reminders" action={{ label: "Add", accessibilityLabel: "Add a reminder", onPress: () => setAdding(true) }}>
      {shown.length ? (
        <Rows>
          {shown.map((r) => (
            <Line key={r.id} checked={r.done} title={r.title} note={`${when(r.at, now)}${!r.done && r.at < now.getTime() ? ", not ticked off" : ""}`} onTick={() => dispatch(toggleReminderDone(r.id))}>
              <IconButton icon="event" size={20} label={`Put ${r.title} in a calendar`} onPress={() => setCalendarFor(r)} />
              <IconButton icon="delete-outline" size={20} label={`Delete ${r.title}`} onPress={() => remove(r)} />
            </Line>
          ))}
        </Rows>
      ) : (
        <T as="body" tone="dim">
          Rings once, at a time you choose.
        </T>
      )}
      <ReminderEditor open={adding} onClose={() => setAdding(false)} />
      <CalendarSheet reminder={calendarFor} onClose={() => setCalendarFor(null)} />
    </Section>
  );
}

const stamp = (ms) => new Date(ms).toISOString().replace(/[-:]|\.\d{3}/g, "");

function CalendarSheet({ reminder, onClose }) {
  const [shown, setShown] = useState(reminder);
  if (reminder && reminder !== shown) setShown(reminder);
  if (!shown) return null;
  const inPhone = async () => {
    onClose();
    try {
      await addToDeviceCalendar({ title: shown.title, startMs: shown.at });
      Toast.show({ type: "success", text1: "It’s in your calendar" });
    } catch (error) {
      Toast.show({ type: "error", text1: error?.message || "The calendar didn’t take it." });
    }
  };
  const inGoogle = () => {
    onClose();
    const q = `text=${encodeURIComponent(shown.title)}&dates=${stamp(shown.at)}/${stamp(shown.at + 15 * 60000)}`;
    Linking.openURL(`https://calendar.google.com/calendar/render?action=TEMPLATE&${q}`).catch(() => Toast.show({ type: "error", text1: "No browser opened." }));
  };
  return (
    <Sheet open={Boolean(reminder)} onClose={onClose} title={`Put “${shown.title}” in…`} width={420}>
      <View style={{ gap: 12 }}>
        {Platform.OS !== "web" ? <Button kind="quiet" wide icon="event-available" label="This phone’s calendar" onPress={inPhone} /> : null}
        <Button kind="quiet" wide icon="open-in-new" label="Google Calendar" onPress={inGoogle} />
      </View>
    </Sheet>
  );
}

function Todos() {
  const dispatch = useDispatch();
  const todos = useSelector((s) => s.home.todos);
  const [draft, setDraft] = useState("");
  const done = todos.filter((t) => t.done);
  const add = () => {
    if (!draft.trim()) return;
    dispatch(addTodo(draft));
    setDraft("");
  };
  const restore = (items) => items.forEach((item) => dispatch(restoreDayItem({ section: "todos", item })));
  return (
    <Section
      title="To-dos"
      action={
        done.length
          ? {
              label: "Clear done",
              onPress: () => {
                dispatch(clearDoneTodos());
                undoToast(`${done.length} done ${done.length === 1 ? "to-do" : "to-dos"} cleared`, () => restore(done));
              },
            }
          : null
      }
    >
      <Field
        label="New to-do"
        hideLabel
        value={draft}
        onChangeText={setDraft}
        onSubmitEditing={add}
        blurOnSubmit={false}
        maxLength={TEXT_MAX.todoTitle}
        returnKeyType="done"
        placeholder="Something to do"
        trailing={<IconButton icon="add" label="Add it" disabled={!draft.trim()} onPress={add} />}
        style={{ marginBottom: 8 }}
      />
      <Rows>
        {todos.map((t) => (
          <Line key={t.id} checked={t.done} title={t.title} onTick={() => dispatch(toggleTodo(t.id))}>
            <IconButton
              icon="delete-outline"
              size={20}
              label={`Delete ${t.title}`}
              onPress={() => {
                dispatch(removeTodo(t.id));
                undoToast(`“${t.title}” deleted`, () => restore([t]));
              }}
            />
          </Line>
        ))}
      </Rows>
    </Section>
  );
}
