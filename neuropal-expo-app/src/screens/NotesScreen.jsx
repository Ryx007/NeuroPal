import { useIsFocused, useNavigation } from "@react-navigation/native";
import { useEffect, useMemo } from "react";
import { useDispatch, useSelector } from "react-redux";

import { InkPreview } from "../components/notes/Ink";
import { Button, Empty, IconButton, Row, Rows, T } from "../components/primitives";
import { Screen } from "../components/Screen";
import { undoToast } from "../components/toast";
import { refreshNotes } from "../services/notesSync";
import { addNote, removeNote, restoreNote } from "../store/slices/notesSlice";
import { nameOf, pageOf } from "../utils/ink";
import { when } from "../utils/time";

/** Every note, the newest first. */
export function NotesScreen() {
  const dispatch = useDispatch();
  const navigation = useNavigation();
  const here = useIsFocused();
  const notes = useSelector((s) => s.notes.items);
  const failed = useSelector((s) => s.notes.error === "server");
  useEffect(() => {
    if (here) refreshNotes();
  }, [here]);

  const open = (id) => navigation.navigate("Note", { id });
  const create = () => open(dispatch(addNote({})).payload.id);
  return (
    <Screen title="Notes" back>
      {failed ? (
        <T as="note" accessibilityLiveRegion="polite" style={{ marginTop: 8 }}>
          Your server didn’t send its notes. These are the ones on this phone.
        </T>
      ) : null}
      {notes.length ? (
        <>
          <Button icon="add" label="New note" onPress={create} style={{ marginTop: 12, marginBottom: 12 }} />
          <Rows>
            {notes.map((note) => (
              <NoteRow
                key={note.id}
                note={note}
                onOpen={open}
                onDelete={() => {
                  dispatch(removeNote(note.id));
                  undoToast("Note deleted", () => dispatch(restoreNote(note)));
                }}
              />
            ))}
          </Rows>
        </>
      ) : (
        <Empty action={{ icon: "add", label: "New note", onPress: create }}>Type or write by hand, on the same page. Notes are kept on this phone and on your server.</Empty>
      )}
    </Screen>
  );
}

function NoteRow({ note, onOpen, onDelete }) {
  const book = useSelector((s) => s.library.docs.find((d) => d.id === note.documentId)?.title);
  const page = useMemo(() => pageOf(note), [note]);
  const name = nameOf(note);
  return (
    <Row
      left={page.strokes.length ? <InkPreview page={page} /> : undefined}
      icon="notes"
      title={name}
      note={[when(note.updatedAt), book ? `in ${book}` : null, note.problem ? "only on this phone" : null].filter(Boolean).join(" · ")}
      onPress={() => onOpen(note.id)}
      right={<IconButton icon="delete-outline" size={22} label={`Delete ${name}`} onPress={onDelete} />}
    />
  );
}
