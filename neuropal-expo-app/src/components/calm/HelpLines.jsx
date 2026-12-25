import { useState } from "react";
import { Linking, Pressable, Text, View } from "react-native";

import { CRISIS_REPLY, HELP_LINES } from "../../services/crisis";
import { usePalette } from "../../theme/ThemeProvider";
import { Button, Icon, T, withAlpha } from "../primitives";
import { openCalm } from "./calm";

// People to call. No connection needed: the phone's own dialler opens with the
// number in it. Shown in the calming steps and with every answer to a message
// that sounds like a crisis.
export function HelpLines() {
  const palette = usePalette();
  const [cantCall, setCantCall] = useState(null);
  return (
    <View style={{ gap: 12 }}>
      <T as="body">If you’re in danger, or you might act on thoughts of hurting yourself, call now or go to someone you trust.</T>
      {HELP_LINES.map((line) => (
        <Pressable
          key={line.tel}
          onPress={() => Linking.openURL(`tel:${line.tel}`).catch(() => setCantCall(line))}
          accessibilityRole="button"
          accessibilityLabel={`${line.number}, ${line.name}. ${line.note}`}
          accessibilityHint="Calls this number"
          style={({ pressed }) => ({
            flexDirection: "row",
            alignItems: "center",
            gap: 16,
            minHeight: 72,
            paddingHorizontal: 18,
            paddingVertical: 12,
            borderRadius: palette.skin === "signal" ? palette.shape.radiusMedium : 20,
            borderWidth: 1.5,
            borderColor: palette.calm,
            backgroundColor: pressed ? withAlpha(palette.calm, 0.2) : "transparent",
          })}
        >
          <Icon name="call" size={26} color={palette.calm} />
          <View style={{ flex: 1 }}>
            <Text style={{ color: palette.calm, fontFamily: palette.fonts.bodyBold, fontSize: 22, lineHeight: 28 }}>{line.number}</Text>
            <T as="strong">{line.name}</T>
            <T as="note">{line.note}</T>
          </View>
        </Pressable>
      ))}
      {cantCall ? (
        <T as="body" accessibilityLiveRegion="assertive">
          {`This device can’t make calls. Dial ${cantCall.number} on another phone.`}
        </T>
      ) : null}
      <T as="note">Somewhere else? Call your local emergency number.</T>
    </View>
  );
}

// The careful answer to a message that sounds like a crisis: the same words
// every time, the numbers, and the steps. Nothing was sent anywhere.
export function CrisisAnswer({ reply = CRISIS_REPLY, style }) {
  return (
    <View style={[{ gap: 16 }, style]}>
      {reply ? (
        <T as="body" selectable>
          {reply}
        </T>
      ) : null}
      <HelpLines />
      <Button tone="calm" icon="spa" label="Open the calming steps" onPress={() => openCalm()} />
    </View>
  );
}
