import { useEffect, useRef, useState } from "react";
import { View } from "react-native";

import { Front } from "../components/Front";
import { Button, Field, T } from "../components/primitives";
import { PasswordField } from "../components/settings/PasswordField";
import { ServerAddress } from "../components/settings/ServerAddress";
import { Sheet } from "../components/Sheet";
import { enterServer, signIn } from "../services/session";
import { apiHost, getApiStatus, labelForCandidate, recheckApi, subscribeApi } from "../store/ApiLink";

// Sign in, or create an account where the server takes new ones. What went wrong
// stands under the field it is about.

const NEED = { email: "Type your email address.", password: "Type your password.", inviteCode: "Type the invite code you were given." };

// What this server wants: { down, signup: "open" | "invite" | "closed" }.
function useServer() {
  const [host, setHost] = useState(apiHost);
  const [state, setState] = useState(getApiStatus().state);
  const [signup, setSignup] = useState("closed");
  useEffect(
    () =>
      subscribeApi((s) => {
        setHost(s.host);
        setState(s.state);
      }),
    []
  );
  useEffect(() => {
    if (state !== "ok") return undefined;
    let here = true;
    fetch(`${host}/api/auth/config`)
      .then((r) => r.json())
      .then((c) => {
        if (!here) return;
        if (c.localMode) enterServer(); // for one person: nothing to sign in to
        else setSignup(c.signup || "invite");
      })
      .catch(() => here && setSignup("invite")); // an older server says nothing about it
    return () => {
      here = false;
    };
  }, [host, state]);
  return { host, down: state === "down", signup };
}

export function LoginScreen() {
  const server = useServer();
  const [wantsAccount, setWantsAccount] = useState(false);
  const [form, setForm] = useState({ email: "", password: "", name: "", inviteCode: "" });
  const [errors, setErrors] = useState({});
  const [busy, setBusy] = useState(false);
  const [changing, setChanging] = useState(false);
  const fields = { email: useRef(null), password: useRef(null), inviteCode: useRef(null) };
  const create = wantsAccount && server.signup !== "closed";
  const invited = create && server.signup === "invite";

  const set = (key) => (value) => {
    setForm((f) => ({ ...f, [key]: value }));
    if (errors[key] || errors.all) setErrors({});
  };
  const wrong = (key, text) => {
    setErrors({ [key || "all"]: text });
    fields[key]?.current?.focus();
  };
  const submit = async () => {
    const missing = ["email", "password", ...(invited ? ["inviteCode"] : [])].find((key) => !form[key].trim());
    if (missing) return wrong(missing, NEED[missing]);
    if (create && form.password.length < 8) return wrong("password", "Use at least 8 characters.");
    setErrors({});
    setBusy(true);
    try {
      await signIn({ ...form, email: form.email.trim(), name: form.name.trim(), inviteCode: form.inviteCode.trim(), create });
    } catch (error) {
      wrong(error.field, error.message);
    }
    setBusy(false);
    return undefined;
  };

  return (
    <Front>
      <T as="note">NeuroPal</T>
      <T as="page" style={{ marginBottom: 24 }}>
        {create ? "Create an account" : "Sign in"}
      </T>
      <View style={{ gap: 20 }}>
        {create ? <Field label="Name" value={form.name} onChangeText={set("name")} placeholder="What Pal calls you" autoComplete="name" textContentType="name" maxLength={80} /> : null}
        <Field
          ref={fields.email}
          label="Email"
          value={form.email}
          onChangeText={set("email")}
          error={errors.email}
          autoCapitalize="none"
          autoCorrect={false}
          autoComplete="email"
          textContentType="emailAddress"
          keyboardType="email-address"
          returnKeyType="next"
          submitBehavior="submit"
          onSubmitEditing={() => fields.password.current?.focus()}
        />
        <PasswordField
          ref={fields.password}
          label="Password"
          value={form.password}
          onChangeText={set("password")}
          error={errors.password}
          helper={create ? "At least 8 characters" : undefined}
          autoComplete={create ? "new-password" : "current-password"}
          textContentType={create ? "newPassword" : "password"}
          returnKeyType={invited ? "next" : "go"}
          onSubmitEditing={() => (invited ? fields.inviteCode.current?.focus() : submit())}
        />
        {invited ? <Field ref={fields.inviteCode} label="Invite code" value={form.inviteCode} onChangeText={set("inviteCode")} error={errors.inviteCode} autoCapitalize="none" autoCorrect={false} returnKeyType="go" onSubmitEditing={submit} /> : null}
        {errors.all ? (
          <T as="body" tone="error" accessibilityLiveRegion="assertive">
            {errors.all}
          </T>
        ) : null}
        <View style={{ gap: 4 }}>
          <Button wide label={create ? "Create account" : "Sign in"} busy={busy} onPress={submit} />
          {server.signup === "closed" ? null : (
            <Button
              kind="plain"
              label={create ? "I have an account" : "Create an account"}
              onPress={() => {
                setWantsAccount(!create);
                setErrors({});
              }}
            />
          )}
        </View>
      </View>

      <View style={{ marginTop: 24, flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
        <T as="note" style={{ flexShrink: 1 }}>{`Server: ${labelForCandidate(server.host)}`}</T>
        <Button kind="plain" label="Change" accessibilityLabel="Change the server" onPress={() => setChanging(true)} />
      </View>
      {server.down ? (
        <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12 }}>
          <T as="note" tone="error" accessibilityLiveRegion="polite" style={{ flexShrink: 1 }}>
            It doesn’t answer.
          </T>
          <Button kind="plain" label="Try again" onPress={() => recheckApi()} />
        </View>
      ) : null}
      <Sheet open={changing} onClose={() => setChanging(false)} title="Server address" width={440}>
        <ServerAddress onDone={() => setChanging(false)} />
      </Sheet>
    </Front>
  );
}
