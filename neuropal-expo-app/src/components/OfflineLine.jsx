import { useEffect, useState } from "react";
import { StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";

import { announce } from "../services/announce";
import { getApiStatus, recheckApi, subscribeApi } from "../store/ApiLink";
import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";
import { Button, Icon, T, withAlpha } from "./primitives";

// One quiet line above the bar while the server can't be reached: the app goes
// on working on the phone. It takes its own room, covers nothing, and is said
// once, politely, when it comes; asking again doesn't make it blink.
const PATIENCE_MS = 2500;

export function OfflineLine() {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const { phone, edge } = useLayout();
  const [down, setDown] = useState(() => getApiStatus().state === "down");
  const [shown, setShown] = useState(false);
  const [trying, setTrying] = useState(false); // the person asked (services/serverWatch.js asks quietly)

  useEffect(() => subscribeApi((s) => setDown(s.state === "down")), []);
  useEffect(() => {
    if (!down) {
      setShown(false);
      return undefined;
    }
    const t = setTimeout(() => {
      setShown(true);
      announce("Can’t reach your server. What you do here is kept on this phone.");
    }, PATIENCE_MS);
    return () => clearTimeout(t);
  }, [down]);

  if (!shown) return null;
  return (
    <View
      style={{
        flexDirection: "row",
        flexWrap: "wrap",
        alignItems: "center",
        columnGap: 10,
        paddingLeft: Math.max(edge, insets.left),
        paddingRight: Math.max(edge, insets.right),
        paddingBottom: phone ? 0 : insets.bottom,
        borderTopWidth: StyleSheet.hairlineWidth,
        borderTopColor: withAlpha(palette.outline, 0.4),
        backgroundColor: palette.surfaceContainer,
      }}
    >
      <Icon name="cloud-off" size={18} />
      <T as="note" style={{ flexGrow: 1, flexShrink: 1 }}>
        Can’t reach your server
      </T>
      <Button
        kind="plain"
        label={trying ? "Trying…" : "Try again"}
        disabled={trying}
        onPress={() => {
          setTrying(true);
          recheckApi().then(() => setTrying(false));
        }}
      />
    </View>
  );
}
