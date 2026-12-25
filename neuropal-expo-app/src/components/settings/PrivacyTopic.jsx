import { useState } from "react";
import { View } from "react-native";

import { exportMyData } from "../../services/exportData";
import { apiHost, labelForCandidate } from "../../store/ApiLink";
import { Button, Section, T } from "../primitives";
import Toast from "../toast";

// Plain words about what is where, and the way to take it along.
export function PrivacyTopic() {
  const [busy, setBusy] = useState(false);
  const run = async () => {
    setBusy(true);
    try {
      const { missing } = await exportMyData();
      Toast.show({ type: "success", text1: "Your data is in the file", text2: missing.length ? `Without ${missing.join(", ")}: the server didn’t answer.` : undefined });
    } catch (error) {
      Toast.show({ type: "error", text1: error?.message || "The file couldn’t be made." });
    }
    setBusy(false);
  };
  return (
    <View>
      <Section title="On this phone" first>
        <T as="body">Everything you make here is kept on this phone first, apart for each account.</T>
      </Section>
      <Section title={`On your server (${labelForCandidate(apiHost)})`}>
        <T as="body">Your documents, notes, highlights and questions, Pal’s chat, how the app looks, and your day (check-ins, anchors, to-dos, brain dump) unless you switch that off.</T>
      </Section>
      <Section title="To an AI service">
        <T as="body">When you ask about a document, use the study tools, talk to Pal, break down a task or describe a picture for the visualizer, your server sends that text to the AI service it uses. Whoever runs the server chooses which one. A message that sounds like a crisis is not sent.</T>
      </Section>
      <Section title="Nobody else">
        <T as="body">Nothing is sold, there are no ads, and nothing counts what you do.</T>
      </Section>
      <Section title="Take it with you">
        <T as="body" style={{ marginBottom: 16 }}>
          One file with everything NeuroPal has of yours, here and on your server. The original files of your documents aren’t in it.
        </T>
        <Button kind="quiet" icon="ios-share" label={busy ? "Collecting…" : "Export my data"} busy={busy} onPress={run} />
        <T as="note" style={{ marginTop: 16 }}>
          To have your account deleted, ask whoever runs your server.
        </T>
      </Section>
    </View>
  );
}
