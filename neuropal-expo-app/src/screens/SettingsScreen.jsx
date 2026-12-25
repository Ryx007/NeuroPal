import { useNavigation, useRoute } from "@react-navigation/native";
import { useState } from "react";
import { ScrollView, View } from "react-native";
import { useSelector } from "react-redux";

import { KeyboardSafeScrollView } from "../components/KeyboardSafeScrollView";
import { Row, Rows, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import { AccountTopic } from "../components/settings/AccountTopic";
import { AdvancedTopic } from "../components/settings/AdvancedTopic";
import { AlarmsTopic } from "../components/settings/AlarmsTopic";
import { DaySyncTopic } from "../components/settings/DaySyncTopic";
import { PrivacyTopic } from "../components/settings/PrivacyTopic";
import { ReadingTopic } from "../components/settings/ReadingTopic";
import { useAlarmStatus } from "../hooks/useAlarmStatus";
import { HOME_SERVER_USER } from "../services/session";
import { apiHost, labelForCandidate } from "../store/ApiLink";
import { useLayout } from "../theme/layout";

// Settings: topics with what is set now at the right. On a phone each opens its
// page; from 700 its panel shows beside the list. Look, Home and Pal have pages
// of their own.

const TOPICS = {
  reading: { title: "Reading voice", icon: "record-voice-over", Body: ReadingTopic },
  alarms: { title: "Alarms", icon: "notifications", Body: AlarmsTopic },
  day: { title: "Sync your day", icon: "sync", Body: DaySyncTopic },
  account: { title: "Account", icon: "person", Body: AccountTopic },
  privacy: { title: "Privacy and your data", icon: "lock", Body: PrivacyTopic },
  advanced: { title: "Advanced", icon: "storage", Body: AdvancedTopic },
};

const cap = (s) => s.charAt(0).toUpperCase() + s.slice(1);

export function SettingsScreen() {
  const navigation = useNavigation();
  const { phone, desktop } = useLayout();
  const look = useSelector((s) => s.look);
  const ui = useSelector((s) => s.ui);
  const email = useSelector((s) => s.auth.email);
  const syncing = useSelector((s) => s.home.sync.enabled);
  const { ring } = useAlarmStatus();
  const [chosen, setChosen] = useState("reading");

  const values = {
    reading: `${ui.wpm} words/min`,
    alarms: ring === "on" ? "On" : ring === "none" ? "Not in a browser" : "Off",
    day: syncing ? "In sync" : "Only here",
    account: !email || email === HOME_SERVER_USER ? "No account" : email,
    advanced: labelForCandidate(apiHost),
  };
  const pages = [
    { route: "Look", icon: "palette", title: "Look", value: look.skin === "signal" ? `Signal, ${look.signal.base}` : `Classic, ${cap(ui.theme)}` },
    { route: "HomeArrange", icon: "dashboard-customize", title: "Arrange Home" },
    { route: "PalBuilder", icon: "face", title: "Your Pal", value: look.pal.name },
  ];
  const list = (
    <Rows>
      {pages.map((p) => (
        <Row key={p.route} icon={p.icon} title={p.title} value={p.value} onPress={() => navigation.navigate(p.route)} />
      ))}
      {Object.entries(TOPICS).map(([id, t]) => (
        <Row key={id} icon={t.icon} title={t.title} value={phone ? values[id] : undefined} selected={!phone && chosen === id} chevron={phone} onPress={() => (phone ? navigation.navigate("Topic", { id }) : setChosen(id))} />
      ))}
    </Rows>
  );
  if (phone) return <Screen title="Settings">{list}</Screen>;

  // Each side scrolls on its own, so a topic always starts at its top.
  const { Body, title } = TOPICS[chosen];
  const inside = { paddingTop: 8, paddingBottom: 40 };
  return (
    <Screen title="Settings" width={desktop ? 1200 : 960} scroll={false}>
      <View style={{ flex: 1, flexDirection: "row", gap: desktop ? 40 : 16 }}>
        <ScrollView style={{ flexGrow: 0, width: desktop ? 384 : 304, marginLeft: -12 }} contentContainerStyle={[inside, { paddingHorizontal: 12 }]}>
          {list}
        </ScrollView>
        <KeyboardSafeScrollView key={chosen} style={{ flex: 1 }} contentContainerStyle={[inside, { paddingHorizontal: 12, maxWidth: 664 }]}>
          <T as="section" style={{ marginTop: 14, marginBottom: 16 }}>
            {title}
          </T>
          <Body />
        </KeyboardSafeScrollView>
      </View>
    </Screen>
  );
}

/** One topic as a page (phones). */
export function TopicScreen() {
  const { params } = useRoute();
  const { title, Body } = TOPICS[params?.id] || TOPICS.advanced;
  return (
    <Screen title={title} back>
      <View style={{ marginTop: 8 }}>
        <Body />
      </View>
    </Screen>
  );
}
