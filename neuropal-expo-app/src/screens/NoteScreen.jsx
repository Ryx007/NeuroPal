import { useIsFocused, useNavigation, useRoute } from "@react-navigation/native";
import { useSelector } from "react-redux";

import { NoteEditor } from "../components/notes/NoteEditor";
import { Empty } from "../components/primitives";
import { Screen } from "../components/Screen";

/** One note, on the whole screen. */
export function NoteScreen() {
  const navigation = useNavigation();
  const id = useRoute().params?.id;
  const here = useIsFocused();
  const note = useSelector((s) => s.notes.items.find((n) => n.id === id));
  // Only while it is looked at: leaving it is what sends it off.
  if (!here) return null;
  const back = () => (navigation.canGoBack() ? navigation.goBack() : navigation.navigate("Notes"));
  if (note) return <NoteEditor key={note.id} note={note} onBack={back} />;
  return (
    <Screen title="Note" back>
      <Empty action={{ label: "All notes", kind: "quiet", onPress: () => navigation.navigate("Notes") }}>This note was deleted.</Empty>
    </Screen>
  );
}
