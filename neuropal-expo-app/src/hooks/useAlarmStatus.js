import { useSyncExternalStore } from "react";

import { getAlarmStatus, subscribeAlarms } from "../services/alarms";

/** Can alarms ring, and to the minute? See services/alarms.js. */
export const useAlarmStatus = () => useSyncExternalStore(subscribeAlarms, getAlarmStatus, getAlarmStatus);
