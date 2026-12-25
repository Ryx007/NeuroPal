import { useRef, useState } from "react";
import { View } from "react-native";
import { useDispatch, useSelector } from "react-redux";

import { TEXT_MAX } from "../../store/slices/homeSlice";
import { addDump, moveDumpLine, removeDump } from "../../store/slices/palSlice";
import { palSay } from "../../theme/tokens";
import { when } from "../../utils/time";
import { Button, Field, IconButton, Rows, T } from "../primitives";
import Toast, { undoToast } from "../toast";

// "Brain dump": a line in, out of the head. It can go on to the minimum day or
// the to-dos, or stay.
export function DumpPanel({ pal }) {
  const dispatch = useDispatch();
  const dump = useSelector((s) => s.pal.dump);
  const [draft, setDraft] = useState("");
  const input = useRef(null);

  const add = () => {
    if (!draft.trim()) return;
    dispatch(addDump(draft));
    setDraft("");
    input.current?.focus?.();
  };
  const move = (line, where) => {
    // A line longer than its new place takes stays here, whole.
    const stays = dispatch(moveDumpLine(line, where));
    Toast.show({ type: "success", text1: where === "day" ? "On your minimum day" : "On your to-dos", text2: stays ? "The whole line stays here too." : undefined });
  };

  return (
    <View>
      <Field
        ref={input}
        label="What’s on your mind"
        hideLabel
        value={draft}
        onChangeText={setDraft}
        onSubmitEditing={add}
        blurOnSubmit={false}
        maxLength={TEXT_MAX.dump}
        returnKeyType="done"
        placeholder="A thought, a worry, a to-do"
        trailing={<IconButton icon="add" label="Keep it" disabled={!draft.trim()} onPress={add} />}
      />
      {dump.length ? (
        <Rows style={{ marginTop: 16 }}>
          {dump.map((line) => (
            <View key={line.id} style={{ paddingVertical: 12 }}>
              <T as="body" selectable>
                {line.text}
              </T>
              <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 20 }}>
                <T as="note">{when(line.at)}</T>
                <Button kind="plain" label="Minimum day" accessibilityLabel={`Put “${line.text}” on your minimum day`} onPress={() => move(line, "day")} />
                <Button kind="plain" label="To-do" accessibilityLabel={`Make “${line.text}” a to-do`} onPress={() => move(line, "todo")} />
                <IconButton
                  icon="delete-outline"
                  size={20}
                  label={`Delete “${line.text}”`}
                  onPress={() => {
                    dispatch(removeDump(line.id));
                    undoToast("Deleted", () => dispatch(addDump(line.text)));
                  }}
                />
              </View>
            </View>
          ))}
        </Rows>
      ) : (
        <T as="body" tone="dim" style={{ marginTop: 24 }}>
          {palSay(pal, "dumpEmpty")}
        </T>
      )}
    </View>
  );
}
