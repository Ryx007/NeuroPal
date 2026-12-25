import "./global.css";

// Buffer polyfill — pairs with the resolver alias in metro.config.js.
// Needed by react-native-svg@^15.10's utils/fetchData.ts, which does
// `import { Buffer } from 'buffer'`. This must run before any
// react-native-svg import. See docs/buffer-fix.md for the full story.
import { Buffer } from "buffer";
if (typeof global.Buffer === "undefined") {
  global.Buffer = Buffer;
}

import { useFonts } from "expo-font";
import * as SplashScreen from "expo-splash-screen";
import { StatusBar } from "expo-status-bar";
import { useEffect } from "react";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import { KeyboardProvider } from "react-native-keyboard-controller";
import { SafeAreaProvider } from "react-native-safe-area-context";

import { CalmHost } from "./src/components/calm/CalmHost";
import { AppNavigator } from "./src/navigation/AppNavigator";
import { AppProviders } from "./src/providers/AppProviders";
import { AppErrorBoundary } from "./src/components/AppErrorBoundary";
import { appStore } from "./src/store";
import { FONT_ASSETS } from "./src/theme/fonts";
import { ThemeProvider, useTheme } from "./src/theme/ThemeProvider";
import { useWidgetBridge } from "./src/widgets/useWidgetBridge";
import { prepareAnnouncer } from "./src/services/announce";

SplashScreen.preventAutoHideAsync();

function AppChrome() {
  // Android home-screen widget ↔ app (a no-op on iOS and web).
  useWidgetBridge();
  const { isLight } = useTheme();
  // Screen-reader announcements on the web need their live regions in the
  // page before the first message (services/announce.js).
  useEffect(() => {
    prepareAnnouncer();
  }, []);

  return (
    <>
      <StatusBar style={isLight ? "dark" : "light"} />
      <AppNavigator />
      {/* Over anything else: any screen, any sheet, the sign-in. */}
      <CalmHost />
    </>
  );
}

export default function App() {
  const [loaded] = useFonts(FONT_ASSETS);

  useEffect(() => {
    if (loaded) {
      SplashScreen.hideAsync();
    }
  }, [loaded]);

  if (!loaded) {
    return null;
  }

  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        {/* Keyboard handling for every screen (react-native-keyboard-controller).
            The app is edge-to-edge on Android and screens pad themselves with
            safe-area insets, so the provider must not add bar padding too. */}
        <KeyboardProvider statusBarTranslucent navigationBarTranslucent>
          <AppProviders>
            <AppErrorBoundary store={appStore}>
              <ThemeProvider>
                <AppChrome />
              </ThemeProvider>
            </AppErrorBoundary>
          </AppProviders>
        </KeyboardProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
