import { useNavigation, useRoute } from "@react-navigation/native";
import { useEffect, useRef, useState } from "react";
import { Pressable, ScrollView, Text, View } from "react-native";
import { KeyboardAvoidingView } from "react-native-keyboard-controller";
import { useSelector } from "react-redux";

import { BreakdownPanel } from "../components/pal/BreakdownPanel";
import { DumpPanel } from "../components/pal/DumpPanel";
import { NowPanel } from "../components/pal/NowPanel";
import { Pal } from "../components/pal/Pal";
import { SitPanel } from "../components/pal/SitPanel";
import { TalkPanel } from "../components/pal/TalkPanel";
import { IconButton, T, withAlpha } from "../components/primitives";
import { Screen } from "../components/Screen";
import { useMinute } from "../hooks/useMinute";
import { helloFor, moodFor } from "../services/palAssistant";
import { checkinToday } from "../services/today";
import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";
import { palSay } from "../theme/tokens";

// Pal: his face beside what he says, his five tools as one row of words, and the
// chosen tool under them. Everything but Talk works without a connection.

const TOOLS = [
  { id: "now", label: "What now?" },
  { id: "breakdown", label: "Break it down" },
  { id: "dump", label: "Brain dump" },
  { id: "sit", label: "Sit with me" },
  { id: "talk", label: "Talk" },
];

export function PalScreen() {
  const navigation = useNavigation();
  const { params } = useRoute();
  const now = useMinute();
  const { short } = useLayout();
  const pal = useSelector((s) => s.look.pal);
  const checkins = useSelector((s) => s.home.checkins);
  const sitting = useSelector((s) => Boolean(s.pal.sit));
  const [tool, setTool] = useState(sitting ? "sit" : "now");
  const state = checkinToday(checkins, now)?.state;

  // Opened for one tool (Home's suggestion, the widget).
  useEffect(() => {
    if (!params?.tool) return;
    setTool(TOOLS.some((t) => t.id === params.tool) ? params.tool : "now");
    navigation.setParams({ tool: undefined });
  }, [params?.tool, navigation]);

  // What he says goes with what is open; overwhelmed, only that he is here.
  const says = state === "red" || tool === "now" || sitting ? helloFor(pal, state) : palSay(pal, tool);
  const head = (
    <View style={{ marginBottom: 16 }}>
      <View style={{ flexDirection: "row", alignItems: "center", gap: 14, minHeight: 64 }}>
        {short ? null : <Pal pal={pal} size={72} mood={moodFor(state)} decorative />}
        <View style={{ flex: 1 }}>
          <T as={short ? "section" : "page"}>{pal.name}</T>
          <T as="body" tone="dim" accessibilityLiveRegion="polite">
            {says}
          </T>
        </View>
        <IconButton icon="edit" size={20} label={`Change how ${pal.name} looks and talks`} onPress={() => navigation.navigate("PalBuilder")} />
      </View>
      <Tools value={tool} onChange={setTool} />
    </View>
  );

  if (tool === "talk") {
    return (
      <KeyboardAvoidingView behavior="padding" style={{ flex: 1 }}>
        <Screen scroll={false} header={head}>
          <TalkPanel pal={pal} state={state} />
        </Screen>
      </KeyboardAvoidingView>
    );
  }
  return (
    <Screen header={head}>
      {tool === "now" ? <NowPanel pal={pal} now={now} navigation={navigation} onOpen={setTool} /> : null}
      {tool === "breakdown" ? <BreakdownPanel pal={pal} onSit={() => setTool("sit")} /> : null}
      {tool === "dump" ? <DumpPanel pal={pal} /> : null}
      {tool === "sit" ? <SitPanel pal={pal} state={state} /> : null}
    </Screen>
  );
}

function Tools({ value, onChange }) {
  const palette = usePalette();
  const { edge } = useLayout();
  const row = useRef(null);
  const places = useRef({});
  const signal = palette.skin === "signal";
  useEffect(() => {
    const x = places.current[value];
    if (x !== undefined) row.current?.scrollTo?.({ x: Math.max(0, x - 40), animated: false });
  }, [value]);
  return (
    <ScrollView ref={row} horizontal showsHorizontalScrollIndicator={false} accessibilityRole="tablist" style={{ marginTop: 16, marginHorizontal: -edge, flexGrow: 0 }} contentContainerStyle={{ paddingHorizontal: edge - 4, gap: 4 }}>
      {TOOLS.map((t) => {
        const on = t.id === value;
        return (
          <Pressable
            key={t.id}
            onLayout={(e) => {
              places.current[t.id] = e.nativeEvent.layout.x;
            }}
            onPress={() => onChange(t.id)}
            accessibilityRole="tab"
            accessibilityState={{ selected: on }}
            aria-selected={on}
            style={({ pressed }) => ({
              minHeight: 48,
              justifyContent: "center",
              paddingHorizontal: 14,
              borderRadius: signal ? palette.shape.radiusControl : 24,
              backgroundColor: on ? palette.selected : pressed ? withAlpha(palette.onSurface, 0.07) : "transparent",
            })}
          >
            <Text style={{ color: on ? palette.selectedInk : palette.onSurface, fontFamily: on ? palette.fonts.bodyBold : palette.fonts.bodyMedium, fontSize: 16, lineHeight: 22 }}>{t.label}</Text>
          </Pressable>
        );
      })}
    </ScrollView>
  );
}
