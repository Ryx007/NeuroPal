import { useState } from "react";
import { View } from "react-native";
import { useSelector } from "react-redux";

import { HOME_SERVER_USER, changePassword, signOut } from "../../services/session";
import { Button, Row, Rows, T } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";
import { PasswordField } from "./PasswordField";

export function AccountTopic() {
  const { email, userName } = useSelector((s) => s.auth);
  const [open, setOpen] = useState(null); // null | "password" | "everywhere"
  const [busy, setBusy] = useState(false);

  if (!email) return <T as="body">Your account shows here once your server answers.</T>;
  if (email === HOME_SERVER_USER) return <T as="body">This server is for one person and has no accounts. There is nothing to sign in to or out of.</T>;

  const everywhere = async () => {
    setBusy(true);
    try {
      await signOut({ everywhere: true });
      Toast.show({ text1: "Signed out on every device" });
    } catch (error) {
      setOpen(null);
      Toast.show({ type: "error", text1: error.message });
    }
    setBusy(false);
  };

  return (
    <View>
      <T as="strong">{userName || email}</T>
      {userName ? <T as="note">{email}</T> : null}
      <Rows style={{ marginTop: 16 }}>
        <Row title="Change password" onPress={() => setOpen("password")} />
        <Row title="Sign out" note="What is on this phone stays for the next time you sign in." onPress={() => signOut()} chevron={false} />
        <Row title="Sign out on every device" onPress={() => setOpen("everywhere")} />
      </Rows>
      <ChangePassword open={open === "password"} onClose={() => setOpen(null)} />
      <Sheet
        open={open === "everywhere"}
        onClose={() => setOpen(null)}
        title="Sign out on every device?"
        width={420}
        footer={
          <>
            <Button label="Sign out everywhere" busy={busy} onPress={everywhere} />
            <Button kind="quiet" label="Stay signed in" onPress={() => setOpen(null)} />
          </>
        }
      >
        <T as="body">Every phone and browser with this account has to sign in again, this one too.</T>
      </Sheet>
    </View>
  );
}

function ChangePassword({ open, onClose }) {
  const [current, setCurrent] = useState("");
  const [next, setNext] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState({});
  const leave = () => {
    setCurrent("");
    setNext("");
    setError({});
    onClose();
  };
  const save = async () => {
    if (!current) return setError({ currentPassword: "Type your current password first." });
    if (next.length < 8) return setError({ newPassword: "Use at least 8 characters." });
    setError({});
    setBusy(true);
    try {
      await changePassword({ currentPassword: current, newPassword: next });
      leave();
      Toast.show({ type: "success", text1: "Password changed", text2: "Other devices have to sign in again." });
    } catch (e) {
      setError({ [e.field || "newPassword"]: e.message });
    }
    setBusy(false);
    return undefined;
  };
  return (
    <Sheet open={open} onClose={leave} title="Change password" width={440} unsaved={Boolean(current || next)} footer={<Button label="Change it" busy={busy} onPress={save} />}>
      <View style={{ gap: 20 }}>
        <PasswordField label="Current password" value={current} onChangeText={setCurrent} autoComplete="current-password" textContentType="password" error={error.currentPassword} />
        <PasswordField label="New password" value={next} onChangeText={setNext} autoComplete="new-password" textContentType="newPassword" helper="At least 8 characters" error={error.newPassword} onSubmitEditing={save} />
      </View>
    </Sheet>
  );
}
