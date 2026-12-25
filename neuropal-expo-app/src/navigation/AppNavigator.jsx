import { createBottomTabNavigator } from "@react-navigation/bottom-tabs";
import { DarkTheme, DefaultTheme, NavigationContainer } from "@react-navigation/native";
import { useEffect, useMemo, useState } from "react";
import { Pressable, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { enableScreens } from "react-native-screens";
import { useSelector } from "react-redux";

import { openCalm } from "../components/calm/calm";
import { OfflineLine } from "../components/OfflineLine";
import { Button, Icon, T } from "../components/primitives";
import { ReminderPopup } from "../components/ReminderPopup";
import { ToastHost } from "../components/toast";
import { DayScreen } from "../screens/DayScreen";
import { FocusScreen } from "../screens/FocusScreen";
import { HomeArrangeScreen } from "../screens/HomeArrangeScreen";
import { HomeScreen } from "../screens/HomeScreen";
import { LibraryScreen } from "../screens/LibraryScreen";
import { LoginScreen } from "../screens/LoginScreen";
import { LookScreen } from "../screens/LookScreen";
import { NoteScreen } from "../screens/NoteScreen";
import { NotesScreen } from "../screens/NotesScreen";
import { OnboardingScreen } from "../screens/OnboardingScreen";
import { PalBuilderScreen } from "../screens/PalBuilderScreen";
import { PalScreen } from "../screens/PalScreen";
import { ReaderScreen } from "../screens/ReaderScreen";
import { SettingsScreen, TopicScreen } from "../screens/SettingsScreen";
import { SimScreen } from "../screens/SimScreen";
import { VisualizerScreen } from "../screens/VisualizerScreen";
import { BAR, useLayout } from "../theme/layout";
import { usePalette, useTheme } from "../theme/ThemeProvider";
import { ALONE, Bar } from "./Bar";
import { goWaiting, navRef } from "./navRef";

// Always so on a phone; a browser has to be told, or the keyboard and screen
// readers also reach the pages that lie under this one.
enableScreens();

const Tabs = createBottomTabNavigator();

// Every page is a neighbour of the four places in the bar and stays mounted once
// opened, so going back finds it as it was. Android's Back goes to the page
// before. The reader keeps running while the voice reads on somewhere else.
const PAGES = [
  ["Home", HomeScreen],
  ["Library", LibraryScreen],
  ["Pal", PalScreen],
  ["Settings", SettingsScreen],
  ["Day", DayScreen],
  ["Focus", FocusScreen],
  ["Notes", NotesScreen],
  ["Note", NoteScreen],
  ["Viz", VisualizerScreen],
  ["Sim", SimScreen],
  ["HomeArrange", HomeArrangeScreen],
  ["PalBuilder", PalBuilderScreen],
  ["Look", LookScreen],
  ["Topic", TopicScreen],
  ["Reader", ReaderScreen],
];

function Pages() {
  const { phone } = useLayout();
  const palette = usePalette();
  return (
    <Tabs.Navigator
      backBehavior="history"
      screenOptions={{ headerShown: false, tabBarPosition: phone ? "bottom" : "left", sceneStyle: { backgroundColor: palette.surface } }}
      tabBar={(props) => (
        <>
          {phone ? <Lines at={props.state.routes[props.state.index].name} /> : null}
          <Bar {...props} />
        </>
      )}
      screenLayout={({ children, route }) =>
        phone ? (
          children
        ) : (
          <View style={{ flex: 1 }}>
            <View style={{ flex: 1 }}>{children}</View>
            <Lines at={route.name} />
          </View>
        )
      }
    >
      {PAGES.map(([name, component]) => (
        <Tabs.Screen key={name} name={name} component={component} />
      ))}
    </Tabs.Navigator>
  );
}

// What is worth knowing on every page with a bar: the voice reading on, and a
// server that can't be reached.
function Lines({ at }) {
  if (ALONE.has(at)) return null;
  return (
    <>
      <ReadingOn />
      <OfflineLine />
    </>
  );
}

function ReadingOn() {
  const palette = usePalette();
  const { edge } = useLayout();
  const playing = useSelector((s) => s.reader.playing);
  const docId = useSelector((s) => s.reader.docId);
  const title = useSelector((s) => s.library.docs.find((d) => d.id === docId)?.title);
  if (!playing || !docId) return null;
  return (
    <Pressable
      onPress={() => navRef.navigate("Reader", { id: docId })}
      accessibilityRole="button"
      accessibilityLabel={`Reading aloud: ${title || "your document"}. Back to the page`}
      style={{ flexDirection: "row", alignItems: "center", gap: 10, minHeight: 48, paddingHorizontal: edge, backgroundColor: palette.selected }}
    >
      <Icon name="graphic-eq" size={20} color={palette.selectedInk} />
      <T as="label" tone="selected" numberOfLines={1} style={{ flex: 1 }}>
        {title || "Reading aloud"}
      </T>
      <Icon name="chevron-right" size={20} color={palette.selectedInk} />
    </Pressable>
  );
}

// A new phone's first question to the server. After two seconds it says so; the
// calming steps never wait for an answer.
function Connecting() {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const [late, setLate] = useState(false);
  useEffect(() => {
    const t = setTimeout(() => setLate(true), 2000);
    return () => clearTimeout(t);
  }, []);
  return (
    <View style={{ flex: 1, backgroundColor: palette.surface, padding: 20, paddingTop: insets.top + 20, paddingBottom: insets.bottom + 20 }}>
      <View style={{ flex: 1, alignItems: "center", justifyContent: "center" }}>{late ? <T as="body" tone="dim" accessibilityLiveRegion="polite">Connecting to your server…</T> : null}</View>
      <Button kind="quiet" tone="calm" icon="spa" label="Calm" onPress={() => openCalm()} style={{ alignSelf: "center" }} />
    </View>
  );
}

export function AppNavigator() {
  const palette = usePalette();
  const { isLight } = useTheme();
  const { bar } = useLayout();
  const loggedIn = useSelector((s) => s.auth.loggedIn);
  const opening = useSelector((s) => s.opening);
  const started = useSelector((s) => s.onboarding.completed);

  const theme = useMemo(() => {
    const base = isLight ? DefaultTheme : DarkTheme;
    return { ...base, colors: { ...base.colors, background: palette.surface, card: palette.surface, text: palette.onSurface, border: palette.outlineVariant, primary: palette.accentText } };
  }, [palette, isLight]);

  if (loggedIn === null || (loggedIn && opening)) return <Connecting />;
  if (!loggedIn) {
    return (
      <>
        <LoginScreen />
        <ToastHost />
      </>
    );
  }
  if (!started) {
    return (
      <>
        <OnboardingScreen />
        <ToastHost />
      </>
    );
  }
  return (
    <NavigationContainer theme={theme} ref={navRef} onReady={goWaiting} documentTitle={{ enabled: false }}>
      <Pages />
      <ToastHost above={bar ? BAR : 0} />
      <ReminderPopup />
    </NavigationContainer>
  );
}
