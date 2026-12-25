import { useEffect, useState } from "react";
import { View } from "react-native";

import { apiClient, describeNetworkError } from "../../services/network";
import { apiHost, getApiStatus, labelForCandidate, recheckApi, subscribeApi } from "../../store/ApiLink";
import { Button, Section, T } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";
import { ServerAddress } from "./ServerAddress";

const PARTS_OF_SERVER = { mongo: "the database", qdrant: "the search index", ollama: "the text search", extractor: "the PDF reader" };

export function AdvancedTopic() {
  const [status, setStatus] = useState(() => ({ ...getApiStatus() }));
  const [broken, setBroken] = useState([]);
  const [asking, setAsking] = useState(false);
  useEffect(() => subscribeApi((s) => setStatus({ ...s })), []);
  useEffect(() => {
    if (status.state !== "ok") return undefined;
    let here = true;
    fetch(`${apiHost}/healthz?deps=1`)
      .then((r) => r.json())
      .then((d) => here && setBroken(Object.entries(d?.deps || {}).filter(([, x]) => !x.up && !x.disabled).map(([k]) => PARTS_OF_SERVER[k] || k)))
      .catch(() => here && setBroken([]));
    return () => {
      here = false;
    };
  }, [status.state, status.host]);

  const said = { ok: "Connected", down: "Can’t be reached", checking: "Asking…", unconfigured: "No address set" }[status.state];
  const rebuild = async () => {
    setAsking(false);
    try {
      const { data } = await apiClient.post("documents/reingest-all", {}, { timeout: 60000 });
      Toast.show({ type: "success", text1: `Preparing ${data.queued} documents again`, text2: "One after the other. The library shows how far it is." });
    } catch (error) {
      Toast.show({ type: "error", text1: describeNetworkError(error) });
    }
  };

  return (
    <View>
      <Section title="Your server" first>
        <T as="body">{`${labelForCandidate(status.host)}: ${said}`}</T>
        {broken.length ? <T as="note" tone="error">{`Not working there: ${broken.join(", ")}.`}</T> : null}
        <Button kind="plain" label={status.checking ? "Asking…" : "Ask again"} disabled={status.checking} onPress={() => recheckApi()} />
        <View style={{ marginTop: 12 }}>
          <ServerAddress />
        </View>
      </Section>
      <Section title="Documents">
        <T as="body">Prepare every document again, with the newest text extraction. For many books this takes hours.</T>
        <Button kind="quiet" label="Prepare all again" onPress={() => setAsking(true)} style={{ marginTop: 12 }} />
      </Section>
      <Sheet
        open={asking}
        onClose={() => setAsking(false)}
        title="Prepare every document again?"
        width={420}
        footer={
          <>
            <Button label="Start" onPress={rebuild} />
            <Button kind="quiet" label="Not now" onPress={() => setAsking(false)} />
          </>
        }
      >
        <T as="body">Your reading places, highlights and questions stay. Asking about a document works again once it is ready.</T>
      </Sheet>
    </View>
  );
}
