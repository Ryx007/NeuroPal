import { useEffect, useRef, useState } from "react";
import { Modal, Platform, TextInput, View } from "react-native";
import { KeyboardAvoidingView } from "react-native-keyboard-controller";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useDispatch } from "react-redux";

import { getSource, saveSource } from "../../services/network";
import { updateDocument } from "../../store/slices/librarySlice";
import { usePalette } from "../../theme/ThemeProvider";
import { Button, IconButton, T } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";

// The source of a Markdown or text document, to change it. Saving has the server
// prepare it again; the reader then shows the new text. What was typed is never
// thrown away without asking (EXA-28).
export function SourceEditor({ doc, onClose }) {
  const palette = usePalette();
  const insets = useSafeAreaInsets();
  const dispatch = useDispatch();
  const [text, setText] = useState(null); // null: on its way
  const [error, setError] = useState(null);
  const [saving, setSaving] = useState(false);
  const [asking, setAsking] = useState(false);
  const before = useRef("");
  const changed = text !== null && text !== before.current;

  const load = () => {
    setError(null);
    getSource(doc.id).then(
      (r) => {
        before.current = r.text;
        setText(r.text);
      },
      (e) => setError(e.message)
    );
  };
  useEffect(load, [doc.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const save = async () => {
    setSaving(true);
    try {
      await saveSource(doc.id, text);
      dispatch(updateDocument({ id: doc.id, status: "pending", progress: 0 }));
      Toast.show({ type: "success", text1: "Saved", text2: "The new text is being prepared." });
      onClose();
    } catch (e) {
      Toast.show({ type: "error", text1: "It wasn’t saved", text2: e.message });
      setSaving(false);
    }
  };
  const leave = () => (changed && !saving ? setAsking(true) : onClose());

  return (
    <Modal visible animationType="none" onRequestClose={leave} statusBarTranslucent navigationBarTranslucent aria-label={`Edit ${doc.title}`}>
      <KeyboardAvoidingView behavior="padding" style={{ flex: 1, backgroundColor: palette.surface }}>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 4, paddingTop: insets.top + 6, paddingBottom: 6, paddingLeft: insets.left + 4, paddingRight: insets.right + 16 }}>
          <IconButton icon="close" label="Close" onPress={leave} />
          <T as="strong" accessibilityRole="header" numberOfLines={1} style={{ flex: 1 }}>
            {doc.title}
          </T>
          <Button label="Save" busy={saving} disabled={!changed} onPress={save} />
        </View>
        {error ? (
          <View style={{ padding: 20, gap: 16 }}>
            <T accessibilityRole="alert">{error}</T>
            <Button kind="quiet" icon="refresh" label="Try again" onPress={load} />
          </View>
        ) : text === null ? (
          <T style={{ padding: 20 }}>Opening…</T>
        ) : (
          <TextInput
            value={text}
            onChangeText={setText}
            multiline
            editable={!saving}
            autoCapitalize="none"
            autoCorrect={false}
            accessibilityLabel="The document’s text"
            style={[
              { flex: 1, width: "100%", maxWidth: 820, alignSelf: "center", paddingHorizontal: 20, paddingTop: 12, paddingBottom: insets.bottom + 20, textAlignVertical: "top", color: palette.onSurface, fontFamily: palette.fonts.mono, fontSize: 15, lineHeight: 23 },
              Platform.OS === "web" ? { outlineStyle: "none" } : null,
            ]}
          />
        )}
        <Sheet
          open={asking}
          onClose={() => setAsking(false)}
          title="Leave without saving?"
          width={420}
          footer={
            <>
              <Button label="Keep editing" onPress={() => setAsking(false)} />
              <Button kind="quiet" label="Leave" onPress={onClose} />
            </>
          }
        >
          <T>What you changed in this text would be lost.</T>
        </Sheet>
      </KeyboardAvoidingView>
    </Modal>
  );
}
