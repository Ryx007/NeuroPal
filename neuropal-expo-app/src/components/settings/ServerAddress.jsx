import { useState } from "react";
import { View } from "react-native";

import { enterServer } from "../../services/session";
import { apiHost, getApiOverride, labelForCandidate, setApiOverride } from "../../store/ApiLink";
import { Button, Field } from "../primitives";

// The server's address, changed by hand. It is tried before it counts; another
// server has its own accounts, so the sign-in starts over there.

function tidy(text) {
  const t = text.trim().replace(/\/+$/, "").replace(/\/api$/, "");
  if (!t || /^https?:\/\//i.test(t)) return t;
  // A home server in the network is http; anything with a real name is https.
  return /^(localhost|\d+\.\d+\.\d+\.\d+|[^.]+)(:\d+)?$/.test(t) ? `http://${t}` : `https://${t}`;
}

export function ServerAddress({ onDone }) {
  const [text, setText] = useState(() => getApiOverride() || "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  const use = async (address) => {
    setBusy(true);
    setError(null);
    const before = apiHost;
    const status = await setApiOverride(address);
    setBusy(false);
    if (status.state !== "ok") {
      setError(`${labelForCandidate(address) || "The server"} doesn’t answer. Check the address, or your connection.`);
      return;
    }
    onDone?.();
    if (status.host !== before) enterServer();
  };

  return (
    <View style={{ gap: 12 }}>
      <Field label="Server address" value={text} onChangeText={setText} onSubmitEditing={() => use(tidy(text))} autoCapitalize="none" autoCorrect={false} keyboardType="url" returnKeyType="go" placeholder="api.example.org" error={error} />
      <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12 }}>
        <Button kind="quiet" label={busy ? "Trying…" : "Use this address"} busy={busy} disabled={!text.trim()} onPress={() => use(tidy(text))} />
        {getApiOverride() ? (
          <Button
            kind="plain"
            label="Back to the usual one"
            disabled={busy}
            onPress={() => {
              setText("");
              use("");
            }}
          />
        ) : null}
      </View>
    </View>
  );
}
