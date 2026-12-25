import { useState } from "react";
import { useDispatch, useSelector } from "react-redux";

import { navRef } from "../../navigation/navRef";
import { removeNote, restoreNote } from "../../store/slices/notesSlice";
import { nameOf } from "../../utils/ink";
import { shareAsMarkdown, shareAsPdf, shareAsPicture, shareAsSvg } from "../../utils/noteExport";
import { Row, Rows } from "../primitives";
import { Sheet } from "../Sheet";
import Toast, { undoToast } from "../toast";

const WAYS = [
  { icon: "picture-as-pdf", title: "Share as PDF", run: shareAsPdf },
  { icon: "image", title: "Share as a picture", run: shareAsPicture },
  { icon: "polyline", title: "Share as a drawing (SVG)", run: shareAsSvg },
  { icon: "description", title: "Share as text (Markdown)", note: "Handwriting stays behind", run: shareAsMarkdown },
];

/** What can be done with the whole note. `onWhole`: draw every part of the page
 * while its picture is taken. */
export function NoteMenu({ open, onClose, note, page, width, height, pageRef, onWhole, onDeleted }) {
  const dispatch = useDispatch();
  const [busy, setBusy] = useState(false);
  const book = useSelector((s) => s.library.docs.find((d) => d.id === note.documentId));

  const share = async ({ run }) => {
    setBusy(true);
    onClose();
    onWhole(true);
    // The sheet is away and the page is drawn.
    await new Promise((r) => setTimeout(r, 350));
    try {
      await run({ ...page, title: nameOf(note), width, height, view: pageRef });
    } catch (error) {
      if (!/cancell?ed|dismissed/i.test(error?.message || "")) Toast.show({ type: "error", text1: "That didn’t work", text2: "The note itself is safe." });
    }
    onWhole(false);
    setBusy(false);
  };

  return (
    <Sheet open={open} onClose={onClose} title="This note" width={440}>
      <Rows>
        {book ? (
          <Row
            icon="menu-book"
            title="Open its document"
            note={book.title}
            onPress={() => {
              onClose();
              navRef.navigate("Reader", { id: book.id });
            }}
          />
        ) : null}
        {WAYS.map((w) => (
          <Row key={w.title} icon={w.icon} title={w.title} note={w.note} disabled={busy} chevron={false} onPress={() => share(w)} />
        ))}
        <Row
          icon="delete-outline"
          title="Delete note"
          tone="error"
          chevron={false}
          onPress={() => {
            onClose();
            dispatch(removeNote(note.id));
            onDeleted();
            undoToast("Note deleted", () => dispatch(restoreNote(note)));
          }}
        />
      </Rows>
    </Sheet>
  );
}
