import { useEffect, useRef, useState } from "react";
import { ScrollView, View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { announce } from "../../services/announce";
import { clearPalChat, sendPalChat } from "../../services/palApi";
import { chatContext } from "../../services/palAssistant";
import { clearChat, pushChat } from "../../store/slices/palSlice";
import { useLayout } from "../../theme/layout";
import { usePalette, useTheme } from "../../theme/ThemeProvider";
import { palSay } from "../../theme/tokens";
import { openCalm } from "../calm/calm";
import { CrisisAnswer } from "../calm/HelpLines";
import { Button, Field, IconButton, T } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";

// "Talk": a plain conversation. A message that sounds like a crisis is answered
// here, with the numbers to call, and is not sent anywhere; the check can miss
// things, and the page says so.

const SHOWN = 12;

function sorry(pal, r) {
  if (r.reason === "mock") return "Demo mode: there is no server to talk to.";
  if (r.reason === "limited") return r.message || "That’s a lot of talk for now. The other tools still work.";
  return palSay(pal, r.reason === "error" ? "talkError" : "talkOffline");
}

export function TalkPanel({ pal, state }) {
  const palette = usePalette();
  const { motionLevel } = useTheme();
  const { edge } = useLayout();
  const dispatch = useDispatch();
  const chat = useSelector((s) => s.pal.chat);
  const anchors = useSelector((s) => s.home.anchors);
  const tasks = useSelector((s) => s.home.tasks);
  const [draft, setDraft] = useState("");
  const [sending, setSending] = useState(false);
  const [clearing, setClearing] = useState(false);
  const list = useRef(null);
  const here = useRef(true);
  useEffect(
    () => () => {
      here.current = false;
    },
    []
  );
  // The newest message from its beginning: a long answer is read from the top.
  const shown = chat.slice(-SHOWN);
  const last = shown.at(-1);
  const lastTop = useRef(0);
  const toLast = () => list.current?.scrollTo?.({ y: Math.max(0, lastTop.current - 60), animated: motionLevel !== "Still" });
  const place = (m) =>
    m === last
      ? (e) => {
          lastTop.current = e.nativeEvent.layout.y;
          toLast();
        }
      : undefined;

  const send = async () => {
    const text = draft.trim();
    if (!text || sending) return;
    setDraft("");
    dispatch(pushChat({ role: "user", text }));
    setSending(true);
    const r = await sendPalChat(text, chatContext({ state, anchors, tasks, pal }));
    const reply = r.reply || sorry(pal, r);
    dispatch(pushChat({ role: "pal", text: reply, crisis: r.crisis, local: !r.reply }));
    if (!here.current) return;
    setSending(false);
    announce(`${pal.name}: ${reply}`);
  };
  const clear = async () => {
    setClearing(false);
    dispatch(clearChat());
    const everywhere = await clearPalChat();
    Toast.show({ text1: everywhere ? "Chat cleared" : "Cleared on this phone", text2: everywhere ? undefined : "Your server can’t be reached. Its copy stays until you clear the chat again." });
  };

  return (
    <View style={{ flex: 1 }}>
      <ScrollView ref={list} style={{ flex: 1, marginHorizontal: -edge }} contentContainerStyle={{ paddingHorizontal: edge, paddingBottom: 16, gap: 12 }} keyboardShouldPersistTaps="handled" onContentSizeChange={toLast}>
        {shown.map((m) =>
          m.role === "user" ? (
            <View key={m.id} onLayout={place(m)} accessible accessibilityLabel={`You: ${m.text}`} style={{ alignSelf: "flex-end", maxWidth: "86%", paddingHorizontal: 16, paddingVertical: 10, borderRadius: palette.skin === "signal" ? palette.shape.radiusMedium : 20, backgroundColor: palette.selected }}>
              <T as="body" tone="selected" selectable>
                {m.text}
              </T>
            </View>
          ) : m.crisis ? (
            <View key={m.id} onLayout={place(m)}>
              <CrisisAnswer reply={m.text} />
            </View>
          ) : (
            <T key={m.id} onLayout={place(m)} as="body" selectable accessibilityLabel={`${pal.name}: ${m.text}`} style={{ maxWidth: "92%" }}>
              {m.text}
            </T>
          )
        )}
        {sending ? <T as="note">{`${pal.name} is thinking…`}</T> : null}
        <T as="note" style={{ marginTop: 8 }}>
          Your messages and today’s plan go to the AI service your server uses. If a message sounds like a crisis, it stays on this phone. The check can miss things.
        </T>
        {chat.length ? <Button kind="plain" label="Clear the chat" onPress={() => setClearing(true)} /> : null}
      </ScrollView>
      {state === "red" && !last?.crisis ? <Button tone="calm" kind="quiet" icon="spa" label="Open the calming steps" onPress={() => openCalm()} style={{ marginBottom: 12 }} /> : null}
      <Field
        label={`Message to ${pal.name}`}
        hideLabel
        value={draft}
        onChangeText={setDraft}
        onSubmitEditing={send}
        maxLength={1000}
        returnKeyType="send"
        placeholder="Write to Pal"
        trailing={<IconButton icon="send" label="Send" disabled={!draft.trim() || sending} onPress={send} />}
        style={{ marginBottom: 12 }}
      />
      <Sheet open={clearing} onClose={() => setClearing(false)} title="Clear the chat?" width={420} footer={<><Button label="Clear it" onPress={clear} /><Button kind="quiet" label="Keep it" onPress={() => setClearing(false)} /></>}>
        <T as="body">It goes from this phone and from your server.</T>
      </Sheet>
    </View>
  );
}
