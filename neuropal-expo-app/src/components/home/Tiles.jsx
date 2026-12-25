import { useState } from "react";
import { Pressable, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { allowExactAlarms, turnOnAlarms } from "../../services/alarms";
import { helloFor, moodFor } from "../../services/palAssistant";
import { whenAnchor } from "../../services/today";
import { useAlarmStatus } from "../../hooks/useAlarmStatus";
import { durationText } from "../../reader-core";
import { TEXT_MAX, addTask, removeTask, renameTask, restoreDayItem, setAnchorStatus, toggleTask } from "../../store/slices/homeSlice";
import { blocksToday, focusLeft, startPhase } from "../../store/slices/focusSlice";
import { useLayout } from "../../theme/layout";
import { usePalette } from "../../theme/ThemeProvider";
import { clock } from "../../utils/time";
import { Cover } from "../Cover";
import { Button, Field, IconButton, Panel, Progress, Row, Rows, Section, T, Tick, withAlpha } from "../primitives";
import { Pal } from "../pal/Pal";
import { useSuggestion } from "../pal/useSuggestion";
import { undoToast } from "../toast";

// Home's tiles. Each keeps the size the person gave it in Arrange home: S is
// one line, M the usual, L everything. They are sections of the page, not boxes;
// the next anchor (or Pal's suggestion) is the one raised panel.

// ---- next anchor ----------------------------------------------------------------

export function AnchorTile({ size, day, now, navigation, onEdit, quiet }) {
  const dispatch = useDispatch();
  const { anchor, minutes, missed } = day;
  const done = (a) => dispatch(setAnchorStatus({ id: a.id, status: "done" }));
  const all = { label: "All anchors", onPress: () => navigation.navigate("Day") };

  if (size === "S" || quiet) {
    return anchor ? (
      <Row
        left={<Tick checked={false} label={`Tick off ${anchor.title}`} onPress={() => done(anchor)} />}
        title={anchor.title}
        value={`${clock(anchor.time)}, ${whenAnchor(minutes)}`}
        chevron={false}
      />
    ) : (
      <Row icon="event-note" title="No anchor left today" onPress={() => navigation.navigate("Day")} />
    );
  }
  return (
    <View>
      {anchor ? (
        <Panel>
          <T as="note">{`${clock(anchor.time)}, ${whenAnchor(minutes)}`}</T>
          <T as="section" accessibilityRole="header" style={{ marginTop: 2 }}>
            {anchor.title}
          </T>
          {anchor.subtitle ? (
            <T as="body" tone="dim" style={{ marginTop: 4 }}>
              {anchor.subtitle}
            </T>
          ) : null}
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
            <Button label="Done" icon="check" accessibilityLabel={`Done: ${anchor.title}`} onPress={() => done(anchor)} />
            <Button kind="quiet" label="Edit" accessibilityLabel={`Edit ${anchor.title}`} onPress={() => onEdit(anchor)} />
          </View>
        </Panel>
      ) : (
        <Suggestion now={now} navigation={navigation} />
      )}
      <AlarmLine />
      {missed.length ? (
        <View style={{ marginTop: 12 }}>
          <T as="note">Not ticked off yet</T>
          {missed.slice(0, size === "L" ? 5 : 1).map(({ anchor: a, minutes: m }) => (
            <View key={a.id} style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
              <Tick checked={false} label={`Tick off ${a.title}, ${whenAnchor(m)}`} onPress={() => done(a)} />
              <T as="body" style={{ flex: 1 }}>{`${a.title}, ${whenAnchor(m)}`}</T>
            </View>
          ))}
        </View>
      ) : null}
      <Button kind="plain" label={all.label} onPress={all.onPress} />
    </View>
  );
}

// Said where the anchors are, and only while something stands in the way.
export function AlarmLine() {
  const { ring, exact } = useAlarmStatus();
  if (ring === "none") return <T as="note" style={{ marginTop: 12 }}>A browser can’t ring for you. Reminders pop up here while this page is open.</T>;
  if (ring !== "on") {
    return (
      <View style={{ marginTop: 12, flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
        <T as="note" style={{ flexShrink: 1 }}>Alarms are off: nothing rings.</T>
        <Button kind="plain" label="Turn on" accessibilityLabel="Turn on alarms" onPress={turnOnAlarms} />
      </View>
    );
  }
  if (exact === false) {
    return (
      <View style={{ marginTop: 12, flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
        <T as="note" style={{ flexShrink: 1 }}>Android may ring up to an hour late.</T>
        <Button kind="plain" label="Allow exact alarms" onPress={allowExactAlarms} />
      </View>
    );
  }
  return null;
}

function Suggestion({ now, navigation }) {
  const { suggestion, doIt, more } = useSuggestion({ now, navigation });
  const pal = useSelector((s) => s.look.pal);
  if (!suggestion) return null;
  return (
    <Panel>
      <T as="note">{`${pal.name} suggests`}</T>
      <T as="section" style={{ marginTop: 2 }}>
        {suggestion.title}
      </T>
      <T as="body" tone="dim" style={{ marginTop: 4 }}>
        {suggestion.why}
      </T>
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
        <Button label="Do it" accessibilityLabel={`Do it: ${suggestion.title}`} onPress={doIt} />
        <Button kind="quiet" label="Something else" onPress={more} />
      </View>
    </Panel>
  );
}

// ---- continue reading -------------------------------------------------------------

export function ReadingTile({ size, document, navigation }) {
  const palette = usePalette();
  const wpm = useSelector((s) => s.ui.wpm);
  const progress = document.readingProgress ?? document.progress ?? 0;
  const left = document.wordCount ? `${durationText(document.wordCount * (1 - progress), wpm)} left` : `${Math.round(progress * 100)} % read`;
  const open = () => navigation.navigate("Reader", { id: document.id });
  const listen = () => navigation.navigate("Reader", { id: document.id, listen: true });
  const listenButton = <IconButton icon="headphones" label={`Listen to ${document.title}`} onPress={listen} fill={palette.selected} color={palette.selectedInk} style={{ borderRadius: 24 }} />;
  if (size === "S") {
    return <Row icon="menu-book" title={document.title} note={left} onPress={open} right={listenButton} accessibilityLabel={`Continue reading ${document.title}, ${left}`} />;
  }
  const w = size === "L" ? 104 : 76;
  return (
    <Section title="Continue reading" first>
      <View style={{ flexDirection: "row", alignItems: "center", gap: 16 }}>
        <Pressable
          onPress={open}
          accessibilityRole="button"
          accessibilityLabel={`Continue reading ${document.title}, ${left}`}
          style={({ pressed }) => ({ flex: 1, flexDirection: "row", alignItems: "center", gap: 16, padding: 8, margin: -8, borderRadius: 12, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.07) : "transparent" })}
        >
          <Cover title={document.title} author={document.subtitle} width={w} />
          <View style={{ flex: 1 }}>
            <T as="strong" numberOfLines={3}>
              {document.title}
            </T>
            {document.chapterTitle || document.subtitle ? (
              <T as="note" numberOfLines={2} style={{ marginTop: 2 }}>
                {document.chapterTitle || document.subtitle}
              </T>
            ) : null}
            <T as="note" style={{ marginTop: 2, color: palette.onSurface }}>
              {left}
            </T>
            <Progress value={progress} style={{ marginTop: 10 }} />
          </View>
        </Pressable>
        {listenButton}
      </View>
    </Section>
  );
}

// ---- minimum day ------------------------------------------------------------------

export function MinimumDayTile({ size, tasks }) {
  const dispatch = useDispatch();
  const [editing, setEditing] = useState(false);
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState("");
  const done = tasks.filter((t) => t.done).length;
  const count = tasks.length ? `${done} of ${tasks.length} done` : "Nothing on it yet";

  const add = () => {
    if (!draft.trim()) return;
    dispatch(addTask(draft));
    setDraft("");
  };
  const remove = (task) => {
    dispatch(removeTask(task.id));
    undoToast(`“${task.title}” is off your minimum day`, () => dispatch(restoreDayItem({ section: "tasks", item: task })));
  };

  if (size === "S" && !open) {
    return <Row icon="checklist" title="Minimum day" value={count} onPress={() => setOpen(true)} accessibilityHint="Shows the list" />;
  }
  const shown = size === "M" && !editing && !open ? tasks.slice(0, 3) : tasks;
  return (
    <Section title="Minimum day" first action={{ label: editing ? "Done" : "Edit", accessibilityLabel: editing ? "Done editing your minimum day" : "Edit your minimum day", onPress: () => setEditing((v) => !v) }}>
      <T as="note" accessibilityLiveRegion="polite" style={{ marginTop: -8, marginBottom: 4 }}>
        {count}
      </T>
      <Rows>
        {shown.map((task) =>
          editing ? (
            <EditTask key={task.id} task={task} onRename={(title) => dispatch(renameTask({ id: task.id, title }))} onRemove={() => remove(task)} />
          ) : (
            <View key={task.id} style={{ flexDirection: "row", alignItems: "center", gap: 4, minHeight: 56 }}>
              <Tick checked={task.done} label={task.title} onPress={() => dispatch(toggleTask(task.id))} />
              <Pressable accessible={false} tabIndex={-1} onPress={() => dispatch(toggleTask(task.id))} style={{ flex: 1, paddingVertical: 8 }}>
                <T as="body" tone={task.done ? "dim" : undefined} style={task.done ? { textDecorationLine: "line-through" } : null}>
                  {task.title}
                </T>
                {task.subtitle ? <T as="note">{task.subtitle}</T> : null}
              </Pressable>
            </View>
          )
        )}
      </Rows>
      {shown.length < tasks.length ? <Button kind="plain" label={`${tasks.length - shown.length} more`} onPress={() => setOpen(true)} /> : null}
      {editing || !tasks.length ? (
        <Field
          label="Add to your minimum day"
          hideLabel
          value={draft}
          onChangeText={setDraft}
          onSubmitEditing={add}
          blurOnSubmit={false}
          maxLength={TEXT_MAX.taskTitle}
          returnKeyType="done"
          placeholder="Something small for today"
          trailing={<IconButton icon="add" label="Add it" disabled={!draft.trim()} onPress={add} />}
          style={{ marginTop: 12 }}
        />
      ) : null}
    </Section>
  );
}

function EditTask({ task, onRename, onRemove }) {
  const [title, setTitle] = useState(task.title);
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 4, paddingVertical: 6 }}>
      <Field label={`Name of “${task.title}”`} hideLabel value={title} onChangeText={setTitle} onBlur={() => (title.trim() ? onRename(title) : setTitle(task.title))} maxLength={TEXT_MAX.taskTitle} style={{ flex: 1 }} />
      <IconButton icon="delete-outline" label={`Remove ${task.title}`} onPress={onRemove} />
    </View>
  );
}

// ---- focus ------------------------------------------------------------------------

export function FocusTile({ size, now, navigation }) {
  const dispatch = useDispatch();
  const focus = useSelector((s) => s.focus);
  const minutes = Math.ceil(focusLeft(focus, now.getTime()) / 60000);
  const words = focus.running ? `${focus.phase === "work" ? "Focus" : "Break"}, ${minutes} min left` : focus.leftMs ? `Paused, ${minutes} min left` : `${minutes} min ${focus.phase === "work" ? "block" : "break"}`;
  const open = () => navigation.navigate("Focus");
  if (size === "S" || focus.running) return <Row icon="timer" title="Focus timer" value={words} onPress={open} />;
  const blocks = blocksToday(focus, now);
  return (
    <Section title="Focus timer" first action={{ label: "Set up", accessibilityLabel: "Set up the focus timer", onPress: open }}>
      <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 16 }}>
        <Button
          kind="quiet"
          icon="play-arrow"
          label={focus.leftMs ? "Go on" : "Start"}
          accessibilityLabel={`${focus.leftMs ? "Go on" : "Start"}: ${words}`}
          onPress={() => dispatch(startPhase({ endsAt: Date.now() + focusLeft(focus) }))}
        />
        <View style={{ flexShrink: 1 }}>
          <T as="body">{words}</T>
          {size === "L" && blocks ? <T as="note">{`${blocks} ${blocks === 1 ? "block" : "blocks"} done today`}</T> : null}
        </View>
      </View>
    </Section>
  );
}

// ---- Pal ---------------------------------------------------------------------------

export function PalTile({ size, state, navigation }) {
  const palette = usePalette();
  const pal = useSelector((s) => s.look.pal);
  const { big } = useLayout();
  const says = helloFor(pal, state);
  return (
    <Pressable
      onPress={() => navigation.navigate("Pal")}
      accessibilityRole="button"
      accessibilityLabel={`${pal.name}: ${says}`}
      accessibilityHint={`Opens ${pal.name}`}
      style={({ pressed }) => ({ flexDirection: "row", alignItems: "center", gap: 14, padding: 8, margin: -8, borderRadius: 12, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.07) : "transparent" })}
    >
      <Pal pal={pal} size={size === "S" || big ? 48 : 72} mood={moodFor(state)} decorative />
      <View style={{ flex: 1 }}>
        <T as="strong">{pal.name}</T>
        <T as="body" tone="dim">
          {says}
        </T>
      </View>
    </Pressable>
  );
}
