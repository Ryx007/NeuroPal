import { useSyncExternalStore } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { describeDaySync } from "../../services/dayModel";
import { getDaySyncStatus, subscribeDaySync } from "../../services/daySync";
import { setDaySyncEnabled } from "../../store/slices/homeSlice";
import { T, Toggle } from "../primitives";

// Day sync's switch and the one line that says how it is going.
export function DaySyncTopic() {
  const dispatch = useDispatch();
  const { enabled, lastSyncAt } = useSelector((s) => s.home.sync);
  const { phase } = useSyncExternalStore(subscribeDaySync, getDaySyncStatus, getDaySyncStatus);
  return (
    <View style={{ gap: 12 }}>
      <Toggle title="Keep my day in sync" note="Check-ins, anchors, minimum day, to-dos and the brain dump, through your own server." value={enabled} onChange={(v) => dispatch(setDaySyncEnabled(v))} />
      <T as="note" accessibilityLiveRegion="polite">
        {describeDaySync({ enabled, phase, lastSyncAt })}
      </T>
    </View>
  );
}
