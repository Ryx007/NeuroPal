import { useFocusEffect, useIsFocused, useNavigation, useRoute } from "@react-navigation/native";
import { StatusBar } from "expo-status-bar";
import { useCallback, useEffect, useState } from "react";
import { AccessibilityInfo, BackHandler, Platform, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { useCalm } from "../components/calm/calm";
import { Empty, T } from "../components/primitives";
import { SkimPanel, TopBar, Zone } from "../components/reader/Bars";
import { OriginalPages } from "../components/reader/OriginalPages";
import { SheetPanel, SidePanel } from "../components/reader/Panels";
import { ReaderPage } from "../components/reader/ReaderPage";
import { SelectionBar } from "../components/reader/SelectionBar";
import { EndPage, Opening, Preparing, PreparingLine, Problem } from "../components/reader/States";
import { ReaderContext, usePageColours, useReader, useReading } from "../components/reader/useReader";
import { Screen } from "../components/Screen";
import { openDocument } from "../reader/session";
import { useTheme } from "../theme/ThemeProvider";

// The reader, over the whole window (docs/READER-UX.md). params: { id, listen, ask }
//
// The document is open while this page is looked at, and as long as its voice
// reads on somewhere else in the app.
export function ReaderScreen() {
  const navigation = useNavigation();
  const { params } = useRoute();
  const here = useIsFocused();
  const [session, setSession] = useState(null);
  const id = params?.id;

  useEffect(() => {
    if (!here || !id) return;
    const { listen, ask } = params;
    setSession(openDocument(id, { listen, ask }));
    if (listen || ask) navigation.setParams({ listen: undefined, ask: undefined });
  }, [here, id, params, navigation]);
  useEffect(() => {
    if (!session) return;
    session.setSeen(here);
    if (here || session.state.voice.on) return;
    session.stop();
    setSession(null);
  }, [here, session]);

  if (!id) {
    return (
      <Screen title="Reader" back>
        <Empty action={{ label: "Open the library", onPress: () => navigation.navigate("Library") }}>No document is open.</Empty>
      </Screen>
    );
  }
  if (!session || session.id !== id) return null;
  const back = () => (navigation.canGoBack() ? navigation.goBack() : navigation.navigate("Library"));
  return (
    <ReaderContext.Provider value={session}>
      <OpenDocument key={session.n} here={here} onBack={back} onLibrary={() => navigation.navigate("Library")} />
    </ReaderContext.Provider>
  );
}

function useScreenReader() {
  const [on, setOn] = useState(false);
  useEffect(() => {
    if (Platform.OS === "web") return undefined; // a browser doesn't say
    AccessibilityInfo.isScreenReaderEnabled().then(setOn);
    const sub = AccessibilityInfo.addEventListener("screenReaderChanged", setOn);
    return () => sub.remove();
  }, []);
  return on;
}

function OpenDocument({ here, onBack, onLibrary }) {
  const r = useReader();
  const insets = useSafeAreaInsets();
  const { palette, skin, motionLevel } = useTheme();
  const { page, ink, dark } = usePageColours();
  const screenReader = useScreenReader();
  const calm = useCalm();
  const still = motionLevel === "Still";
  const [width, setWidth] = useState(0); // of all of it, the panel beside the page too
  const [size, setSize] = useState({ width: 0, height: 0 });
  const [heights, setHeights] = useState({ top: insets.top + 56, panel: 150, zone: insets.bottom + 64 });
  const measured = (what) => (h) => setHeights((was) => (was[what] === h ? was : { ...was, [what]: h }));

  const phase = useReading((s) => s.phase);
  const book = useReading((s) => s.book);
  const skim = useReading((s) => s.skim);
  const original = useReading((s) => s.original !== null);
  const finished = useReading((s) => s.finished);
  const pinching = useReading((s) => s.pinching);

  // For a screen reader the bars stay, above and below the page. Without a page
  // the upper one is the only way anywhere.
  const fixed = screenReader;
  const top = fixed || skim || original || phase !== "open";
  const covered = original || finished || phase !== "open";

  useEffect(() => r.setLook({ palette, skin, still, screenReader }), [r, palette, skin, still, screenReader]);
  useEffect(() => r.setFixed(fixed), [r, fixed]);
  // The text is laid out clear of the clock and above whatever stands at the bottom.
  const air = insets.top + (size.height && size.height < 480 ? 6 : 14);
  useEffect(() => r.setInsets(fixed ? 14 : air, fixed ? 14 : heights.zone), [r, fixed, air, heights.zone]);
  useEffect(() => r.setSkimBars(heights.top + 12, heights.panel + 12), [r, heights.top, heights.panel]);
  useEffect(() => {
    if (calm.open) r.pause();
  }, [r, calm.open]);

  useFocusEffect(
    useCallback(() => {
      const sub = BackHandler.addEventListener("hardwareBackPress", () => r.backOut());
      return () => sub.remove();
    }, [r])
  );
  useKeys(r, here);

  return (
    <View style={{ flex: 1, flexDirection: "row", backgroundColor: page }} onLayout={(e) => setWidth(e.nativeEvent.layout.width)}>
      {here ? <StatusBar style={(top ? palette.dark : dark) ? "light" : "dark"} /> : null}
      <View style={{ flex: 1 }} onLayout={(e) => setSize({ width: e.nativeEvent.layout.width, height: e.nativeEvent.layout.height })}>
        {fixed ? <TopBar onBack={onBack} onHeight={measured("top")} /> : null}
        <View style={{ flex: 1, overflow: "hidden" }}>
          <View style={StyleSheet.absoluteFill} aria-hidden={covered} importantForAccessibility={covered ? "no-hide-descendants" : "auto"} pointerEvents={covered ? "none" : "auto"}>
            <ReaderPage session={r} colour={page} />
          </View>
          {book && !covered && !skim && !fixed ? <Zone book={book} onHeight={measured("zone")} /> : null}
          {skim && book && !covered ? <SkimPanel book={book} onHeight={measured("panel")} style={{ position: "absolute", left: 0, right: 0, bottom: 0 }} /> : null}
          <SelectionBar width={size.width} height={size.height} />
          {phase === "opening" ? <Opening onBack={onBack} /> : phase === "preparing" ? <Preparing onBack={onBack} /> : phase === "problem" ? <Problem onBack={onBack} /> : null}
          {finished ? <EndPage onBack={onLibrary} /> : null}
          <PreparingLine />
          <OriginalPages top={fixed ? 0 : heights.top} />
          {pinching === null ? null : (
            <View pointerEvents="none" style={[StyleSheet.absoluteFill, { alignItems: "center", justifyContent: "center" }]}>
              <T as="page" style={{ paddingHorizontal: 20, paddingVertical: 10, borderRadius: 16, overflow: "hidden", color: page, backgroundColor: ink }}>
                {pinching}
              </T>
            </View>
          )}
          {top && !fixed ? <TopBar onBack={onBack} onHeight={measured("top")} style={{ position: "absolute", left: 0, right: 0, top: 0 }} /> : null}
        </View>
        {fixed && book && !covered ? <SkimPanel book={book} turns onHeight={measured("panel")} /> : null}
      </View>
      <SidePanel width={width} />
      <SheetPanel width={width} />
    </View>
  );
}

/** A keyboard in the browser. (On a phone the keys come through reader/device.js.) */
function useKeys(r, here) {
  useEffect(() => {
    if (Platform.OS !== "web" || !here) return undefined;
    const onKey = (e) => {
      if (e.defaultPrevented || e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return;
      const t = e.target instanceof Element ? e.target : null;
      if (document.querySelector('[aria-modal="true"]') || t?.closest('input, textarea, [role="tab"], [role="slider"], [role="radio"]')) return;
      if ((e.key === " " || e.key === "Enter") && t?.closest('button, [role="button"], a')) return;
      if (r.key(e.key, e.shiftKey)) e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [r, here]);
}
