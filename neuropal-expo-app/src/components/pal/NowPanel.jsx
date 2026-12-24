import { View } from "react-native";

import { palSay } from "../../theme/tokens";
import { StateWords, useCheckIn } from "../home/CheckIn";
import { Button, Panel, T } from "../primitives";
import { useSuggestion } from "./useSuggestion";

// "What now?": one next step for this moment, in the raised panel.
export function NowPanel({ pal, now, navigation, onOpen }) {
  const checkIn = useCheckIn();
  const { state, suggestion, accepted, doIt, more } = useSuggestion({ now, navigation, onOpen });
  if (!suggestion) return null;
  const calm = suggestion.action.type === "calm";
  return (
    <View style={{ gap: 24 }}>
      <Panel>
        <View accessibilityLiveRegion="polite">
          <T as="section">{suggestion.title}</T>
          <T as="body" tone="dim" style={{ marginTop: 6 }}>
            {suggestion.why}
          </T>
        </View>
        {accepted ? (
          <T as="strong" style={{ marginTop: 16 }}>
            {palSay(pal, "ack")}
          </T>
        ) : null}
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, marginTop: 16 }}>
          {accepted ? null : <Button tone={calm ? "calm" : undefined} icon={calm ? "spa" : undefined} label={calm ? "Open the calming steps" : "Do it"} accessibilityLabel={calm ? undefined : `Do it: ${suggestion.title}`} onPress={doIt} />}
          <Button kind="quiet" label="Something else" onPress={more} />
        </View>
      </Panel>
      {state ? null : (
        <View style={{ gap: 12 }}>
          <T as="body">How are you right now? It helps to pick.</T>
          <StateWords onPick={(s) => checkIn(s)} />
        </View>
      )}
    </View>
  );
}
