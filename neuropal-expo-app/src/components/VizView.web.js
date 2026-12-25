import { View } from "react-native";

/** The same page in a browser: an iframe that may only run its own script. */
export function VizView({ html, color }) {
  return (
    <View style={{ flex: 1 }}>
      <iframe srcDoc={html} title="Simulation" sandbox="allow-scripts" style={{ border: "none", width: "100%", height: "100%", background: color }} />
    </View>
  );
}
