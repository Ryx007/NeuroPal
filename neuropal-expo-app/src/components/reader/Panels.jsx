import { useEffect, useState } from "react";
import { Platform, ScrollView, StyleSheet, useWindowDimensions, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { usePalette } from "../../theme/ThemeProvider";
import { IconButton, T, withAlpha } from "../primitives";
import { Sheet } from "../Sheet";
import { AskPanel } from "./AskPanel";
import { ContentsPanel } from "./ContentsPanel";
import { DisplayPanel } from "./DisplayPanel";
import { SearchPanel } from "./SearchPanel";
import { AboutPanel, GoToPanel, MorePanel, NotePanel, RecapPanel, SleepPanel, SpeedPanel, VoicePanel } from "./SmallPanels";
import { StudyPanel } from "./StudyPanel";
import { useReader, useReading } from "./useReader";

// What opens around the page, one thing at a time: a sheet from below on a phone,
// a dialog from 700; lists and tools stand beside the page from 840, where a
// choice leaves them open.

const PANELS = {
  contents: { title: "Contents", Body: ContentsPanel, beside: true, tall: true },
  search: { title: "Search in this document", Body: SearchPanel, beside: true, tall: true },
  ask: { title: "Ask about this document", Body: AskPanel, beside: true, tall: true },
  study: { title: "Study", Body: StudyPanel, beside: true },
  display: { title: "Display options", Body: DisplayPanel, beside: true, clear: true },
  recap: { title: "Catch me up", Body: RecapPanel, beside: true },
  more: { title: "More", Body: MorePanel },
  about: { title: "About this document", Body: AboutPanel },
  goto: { title: "Go to page", Body: GoToPanel },
  note: { title: "Note", Body: NotePanel },
  speed: { title: "Speed", Body: SpeedPanel },
  sleep: { title: "Sleep timer", Body: SleepPanel },
  voice: { title: "Voice", Body: VoicePanel },
};
const WIDE = 840;
const stay = () => {};

/** Beside the page. */
export function SidePanel({ width }) {
  const r = useReader();
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const panel = useReading((s) => s.panel);
  const p = PANELS[panel];
  if (!p?.beside || width < WIDE) return null;
  const { Body } = p;
  return (
    <View
      accessibilityLabel={p.title}
      role={Platform.OS === "web" ? "complementary" : undefined}
      style={{ width: Math.min(400, width * 0.42), paddingTop: insets.top, paddingRight: insets.right, backgroundColor: palette.surfaceContainer, borderLeftWidth: StyleSheet.hairlineWidth, borderLeftColor: withAlpha(palette.outline, 0.6) }}
    >
      <View style={{ flexDirection: "row", alignItems: "center", minHeight: 56, paddingLeft: 20, paddingRight: 8 }}>
        <T as="section" style={{ flex: 1 }}>
          {p.title}
        </T>
        <IconButton icon="close" label={`Close ${p.title}`} onPress={() => r.close()} />
      </View>
      {p.tall ? (
        <View style={{ flex: 1, paddingBottom: insets.bottom }}>
          <Body key={panel} onGo={stay} />
        </View>
      ) : (
        <ScrollView key={panel} keyboardShouldPersistTaps="handled" contentContainerStyle={{ paddingHorizontal: 20, paddingTop: 4, paddingBottom: insets.bottom + 24 }}>
          <Body onGo={stay} />
        </ScrollView>
      )}
    </View>
  );
}

/** Over the page. */
export function SheetPanel({ width }) {
  const r = useReader();
  const { height } = useWindowDimensions();
  const panel = useReading((s) => s.panel);
  const now = panel && !(PANELS[panel].beside && width >= WIDE) ? panel : null;
  // What is in it stays while it slides away.
  const [last, setLast] = useState(now);
  useEffect(() => {
    if (now) setLast(now);
  }, [now]);
  const p = PANELS[now ?? last];
  if (!p) return null;
  const { Body } = p;
  const leave = () => r.close();
  return (
    <Sheet open={Boolean(now)} onClose={leave} title={p.title} scroll={!p.tall} clear={p.clear}>
      {p.tall ? (
        <View style={{ height: height * 0.72, flexShrink: 1 }}>
          <Body key={now ?? last} onGo={leave} />
        </View>
      ) : (
        <Body key={now ?? last} onGo={leave} />
      )}
    </Sheet>
  );
}
