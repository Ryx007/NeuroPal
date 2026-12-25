import { Component } from "react";
import { Linking, Pressable, ScrollView, Text } from "react-native";

import { HELP_LINES } from "../services/crisis";
import { applyAppearance } from "../store/appearance";
import { normalizeAppearance } from "../theme/tokens";

// Last line of defence: an error in a screen shows this page instead of an empty
// app. Its colours are fixed (the theme itself may be what broke), it can reset
// the look (a broken one that syncs is the one cause nobody gets out of alone;
// the reset is stamped now, so it replaces the copy on the server too), and it
// has the numbers to call, because the calming steps may be gone with the rest.
export class AppErrorBoundary extends Component {
  constructor(props) {
    super(props);
    this.state = { error: null };
  }

  static getDerivedStateFromError(error) {
    return { error };
  }

  componentDidCatch(error, info) {
    console.error("[NeuroPal] a screen crashed:", error, info?.componentStack);
  }

  retry = () => this.setState({ error: null });

  resetLook = () => {
    try {
      this.props.store.dispatch(applyAppearance(normalizeAppearance({ updatedAt: new Date().toISOString() })));
    } catch (e) {
      // even if the store is unhappy, still try to render again
    }
    this.setState({ error: null });
  };

  render() {
    const { error } = this.state;
    if (!error) return this.props.children;
    const button = (label, onPress, primary) => (
      <Pressable
        key={label}
        onPress={onPress}
        accessibilityRole="button"
        style={{
          minHeight: 48,
          paddingHorizontal: 18,
          marginTop: 12,
          borderRadius: 14,
          alignItems: "center",
          justifyContent: "center",
          backgroundColor: primary ? "#FF7F8E" : "transparent",
          borderWidth: primary ? 0 : 1.5,
          borderColor: "#9F8D91",
        }}
      >
        <Text style={{ color: primary ? "#4A0316" : "#E4E2E1", fontSize: 16, fontWeight: "600" }}>{label}</Text>
      </Pressable>
    );
    return (
      <ScrollView style={{ flex: 1, backgroundColor: "#131313" }} contentContainerStyle={{ padding: 24, paddingTop: 72 }}>
        <Text accessibilityRole="header" style={{ color: "#E4E2E1", fontSize: 26, fontWeight: "700" }}>
          Something broke on this screen
        </Text>
        <Text style={{ color: "#D0C6C8", fontSize: 16, lineHeight: 23, marginTop: 10 }}>
          What you made is safe. Try again. If it keeps happening, reset the look: skin, colours, Pal and Home go back to how they were at first.
        </Text>
        {button("Try again", this.retry, true)}
        {button("Reset the look", this.resetLook, false)}
        <Text accessibilityRole="header" style={{ color: "#E4E2E1", fontSize: 18, fontWeight: "700", marginTop: 32 }}>
          If you need someone now
        </Text>
        {HELP_LINES.map((line) => button(`${line.name}: ${line.number}`, () => Linking.openURL(`tel:${line.tel}`).catch(() => {}), false))}
        <Text selectable style={{ color: "#9F8D91", fontSize: 12, marginTop: 24 }}>
          {String(error?.message || error).slice(0, 300)}
        </Text>
      </ScrollView>
    );
  }
}
