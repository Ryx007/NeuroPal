import { View } from "react-native";

import { useAlarmStatus } from "../../hooks/useAlarmStatus";
import { allowExactAlarms, turnOnAlarms } from "../../services/alarms";
import { Button, T } from "../primitives";

export function AlarmsTopic() {
  const { ring, exact } = useAlarmStatus();
  if (ring === "none") return <T as="body">A browser can’t ring for you. Reminders pop up here while the page is open. In the phone app, anchors, reminders and the focus timer ring.</T>;
  return (
    <View style={{ gap: 20 }}>
      <T as="body">{ring === "on" ? "On. Anchors, reminders and the focus timer ring, also with the screen off." : "Off. Nothing rings: no anchor, no reminder, no focus timer."}</T>
      {ring === "on" ? null : <Button label="Turn on alarms" onPress={turnOnAlarms} />}
      {exact === false ? (
        <View style={{ gap: 12 }}>
          <T as="body">To save battery, Android may ring up to an hour late. Allow exact alarms and they come on the minute.</T>
          <Button kind={ring === "on" ? "main" : "quiet"} label="Allow exact alarms" onPress={allowExactAlarms} />
        </View>
      ) : null}
      <T as="note">On a locked phone, medication says only “Medication” and the time.</T>
    </View>
  );
}
