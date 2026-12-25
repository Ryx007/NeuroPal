import { useFocusEffect, useNavigation } from "@react-navigation/native";
import { useCallback, useEffect, useMemo, useState } from "react";
import { AppState, View } from "react-native";
import { useSelector } from "react-redux";

import { CheckIn } from "../components/home/CheckIn";
import { AnchorTile, FocusTile, MinimumDayTile, PalTile, ReadingTile } from "../components/home/Tiles";
import { refreshLibrary } from "../components/library/library";
import { AnchorEditor } from "../components/planner/AnchorEditor";
import { Button, Row, Rows, Section, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import { FieldStrip } from "../components/signal/FieldStrip";
import Toast from "../components/toast";
import { useMinute } from "../hooks/useMinute";
import { isMedicine } from "../services/alarmPlan";
import { ringNow } from "../services/alarms";
import { anchorsInRange } from "../services/locationAnchors";
import { anchorsToday, checkinToday, greeting } from "../services/today";
import { selectResumeDocument } from "../store/selectors";
import { useLayout } from "../theme/layout";
import { effectiveTiles, homeForSkin } from "../theme/tokens";

// Home: the day at a glance, in the order and sizes the person chose (Arrange
// home). Overwhelmed, the page goes quiet: the way to the calming steps, what
// comes next, and the rest only when asked for.

const TOOLS = [
  { route: "Day", icon: "event-note", title: "Anchors, reminders and to-dos" },
  { route: "Notes", icon: "draw", title: "Notes" },
  { route: "Focus", icon: "timer", title: "Focus timer", tile: "focus" },
  { route: "Viz", icon: "insights", title: "Physics visualizer" },
];

export function HomeScreen() {
  const navigation = useNavigation();
  const now = useMinute();
  const { phone, desktop, short } = useLayout();
  const name = useSelector((s) => s.auth.userName);
  const home = useSelector((s) => s.home);
  const look = useSelector((s) => s.look);
  const resume = useSelector(selectResumeDocument);
  const [editing, setEditing] = useState(null); // null | { anchor? }
  const [showAll, setShowAll] = useState(false);

  const today = checkinToday(home.checkins, now);
  const quiet = today?.state === "red" && !showAll;
  const day = useMemo(() => anchorsToday(home.anchors, now), [home.anchors, now]);
  usePlaces(home.anchors);
  useReadElsewhere();

  const tiles = effectiveTiles(homeForSkin(look.home, look.skin), now).filter((t) => (t.id !== "reading" || resume) && (!quiet || t.id === "state" || t.id === "anchor"));
  const draw = ({ id, size }) => {
    if (id === "state") return <CheckIn size={size} today={today} level={home.nervousLevel} />;
    if (id === "anchor") return <AnchorTile size={size} day={day} now={now} navigation={navigation} quiet={quiet} onEdit={(anchor) => setEditing({ anchor })} />;
    if (id === "reading") return <ReadingTile size={size} document={resume} navigation={navigation} />;
    if (id === "mvd") return <MinimumDayTile size={size} tasks={home.tasks} />;
    if (id === "focus") return <FocusTile size={size} now={now} navigation={navigation} />;
    if (id === "pal") return <PalTile size={size} state={today?.state} navigation={navigation} />;
    return null;
  };
  const column = (list) =>
    list.map((t, i) => (
      <View key={t.id} style={{ marginTop: i ? 32 : 0 }}>
        {draw(t)}
      </View>
    ));

  const more = quiet ? (
    <Button kind="plain" label="Show the rest of the page" onPress={() => setShowAll(true)} style={{ marginTop: 24 }} />
  ) : (
    <Section title="More">
      <Rows>
        {TOOLS.filter((tool) => !tiles.some((t) => t.id === tool.tile)).map((tool) => (
          <Row key={tool.route} icon={tool.icon} title={tool.title} onPress={() => navigation.navigate(tool.route)} />
        ))}
        <Row icon="dashboard-customize" title="Arrange Home" onPress={() => navigation.navigate("HomeArrange")} />
      </Rows>
    </Section>
  );

  const two = !phone && !quiet;
  const large = tiles.filter((t) => t.size === "L");
  const small = tiles.filter((t) => t.size !== "L");
  const [left, right] = large.length ? [large, small] : [small.filter((_, i) => i % 2 === 0), small.filter((_, i) => i % 2)];

  return (
    <Screen width={desktop ? 1200 : 960} header={<FieldStrip calm={quiet} />}>
      <T as="page">{name ? `${greeting(now)}, ${name}` : greeting(now)}</T>
      <T as="body" tone="dim" style={{ marginBottom: short ? 16 : 28 }}>
        {now.toLocaleDateString([], { weekday: "long", day: "numeric", month: "long" })}
      </T>
      {two ? (
        <View style={{ flexDirection: "row", gap: desktop ? 64 : 40 }}>
          <View style={{ flex: 11 }}>{column(left)}</View>
          <View style={{ flex: 9 }}>
            {column(right)}
            {more}
          </View>
        </View>
      ) : (
        <>
          {column(tiles)}
          {more}
        </>
      )}
      <AnchorEditor open={Boolean(editing)} anchor={editing?.anchor} onClose={() => setEditing(null)} />
    </Screen>
  );
}

// Anchors that belong to a place: when Home comes to the front inside one, it
// says so and rings once.
function usePlaces(anchors) {
  useFocusEffect(
    useCallback(() => {
      let here = true;
      anchorsInRange(anchors).then((hits) => {
        if (!here) return;
        for (const a of hits) {
          Toast.show({ text1: a.title, text2: "You’re at this anchor’s place." });
          const medicine = isMedicine(a);
          ringNow({ id: `np.place.${a.id}`, channel: medicine ? "medication" : "anchor", title: medicine ? "Medication" : a.title, body: "You’re at this anchor’s place." });
        }
      });
      return () => {
        here = false;
      };
    }, [anchors])
  );
}

// What was read on another device: the list is asked for at the start, after a
// sign-in and when the app comes back, so that "Continue reading" (and Pal's
// idea) is about the right document. The library asks for itself when opened.
function useReadElsewhere() {
  useEffect(() => {
    refreshLibrary();
    const sub = AppState.addEventListener("change", (next) => {
      if (next === "active") refreshLibrary();
    });
    return () => sub.remove();
  }, []);
}
