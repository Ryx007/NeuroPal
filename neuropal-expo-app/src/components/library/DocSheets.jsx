import { useEffect, useState } from "react";
import { View } from "react-native";
import { useDispatch } from "react-redux";

import { forgetDocument, savedDocument } from "../../reader/offline";
import { openNow } from "../../reader/session";
import { ago, authorOf, counted, dayText, docFacts, typeLabel } from "../../reader/words";
import { deleteDocument, renameDocument } from "../../services/network";
import { clearDeck } from "../../store/slices/flashcardsSlice";
import { removeDocument, updateDocument } from "../../store/slices/librarySlice";
import { forgetAnswers } from "../../store/slices/readerSlice";
import { Button, Field, Row, Rows, T } from "../primitives";
import { Sheet } from "../Sheet";
import Toast from "../toast";
import { isFinished } from "./library";

// What opens for a document in the library: its menu, renaming, details, and the
// question before it is deleted. `ask` = { what: "menu" | "rename" | "details" |
// "delete", docs: [doc, …] } or null.

export function DocSheets({ ask, wpm, saved, onAsk, onAction, onDeleted }) {
  // What is in a sheet stays while it slides away.
  const [last, setLast] = useState(ask);
  useEffect(() => {
    if (ask) setLast(ask);
  }, [ask]);
  const { what, docs } = ask ?? last ?? {};
  if (!what) return null;
  const close = () => onAsk(null);
  const [doc] = docs;
  const common = { open: Boolean(ask), onClose: close };
  if (what === "rename") return <Rename key={doc.id} {...common} doc={doc} />;
  if (what === "details") return <Details {...common} doc={doc} wpm={wpm} />;
  if (what === "delete") return <Delete {...common} docs={docs} onDeleted={onDeleted} />;

  const facts = docFacts(doc, wpm);
  const act = (action) => () => {
    close();
    onAction(doc, action);
  };
  const readable = !facts.failed;
  return (
    <Sheet {...common} title={doc.title} width={420}>
      <Rows>
        {readable ? <Row icon="menu-book" title="Open" chevron={false} onPress={act("open")} /> : null}
        {readable && !facts.preparing ? <Row icon="headphones" title="Listen" chevron={false} onPress={act("listen")} /> : null}
        {readable && !facts.preparing ? <Row icon="forum" title="Ask about it" chevron={false} onPress={act("ask")} /> : null}
        {facts.failed ? <Row icon="refresh" title="Try again" chevron={false} onPress={act("retry")} /> : null}
        <Row icon="info-outline" title="Details" chevron={false} onPress={() => onAsk({ what: "details", docs })} />
        <Row icon="edit" title="Rename" chevron={false} onPress={() => onAsk({ what: "rename", docs })} />
        {doc.type === "md" || doc.type === "txt" ? <Row icon="edit-note" title="Edit the text" chevron={false} onPress={act("edit")} /> : null}
        {readable && !facts.preparing ? <Row icon={facts.finished ? "remove-done" : "done-all"} title={facts.finished ? "Mark as unread" : "Mark as finished"} chevron={false} onPress={act("finished")} /> : null}
        {readable && !facts.preparing ? <Row icon="offline-pin" title={saved === "pinned" ? "Don’t keep on this device" : "Keep on this device"} chevron={false} onPress={act("keep")} /> : null}
        <Row icon="delete-outline" title="Delete" tone="error" chevron={false} onPress={() => onAsk({ what: "delete", docs })} />
      </Rows>
    </Sheet>
  );
}

function Rename({ open, onClose, doc }) {
  const dispatch = useDispatch();
  const [title, setTitle] = useState(doc.title);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const next = title.trim();
  const save = async () => {
    if (!next || next === doc.title) return onClose();
    setBusy(true);
    setError(null);
    try {
      await renameDocument(doc.id, next);
      dispatch(updateDocument({ id: doc.id, title: next }));
      onClose();
    } catch (e) {
      setError(e.message);
    }
    return setBusy(false);
  };
  return (
    <Sheet open={open} onClose={onClose} title="Rename" width={420} unsaved={next !== doc.title && Boolean(next)} footer={<Button label="Save" busy={busy} disabled={!next} onPress={save} />}>
      <Field label="Title" value={title} onChangeText={setTitle} onSubmitEditing={save} error={error} autoFocus maxLength={300} returnKeyType="done" />
    </Sheet>
  );
}

const megabytes = (bytes) => `${(bytes / 1024 / 1024).toFixed(bytes < 1024 * 1024 ? 2 : 1)} MB`;

function Details({ open, onClose, doc, wpm }) {
  const [copy, setCopy] = useState(null);
  useEffect(() => {
    let here = true;
    savedDocument(doc.id).then((d) => here && setCopy(d));
    return () => {
      here = false;
    };
  }, [doc.id]);
  const facts = docFacts(doc, wpm);
  const rows = [
    ["Title", doc.title],
    ["Author", authorOf(doc)],
    ["Kind", typeLabel(doc.type)],
    ["Length", [doc.pageCount ? counted(doc.pageCount, "page") : "", doc.wordCount ? counted(doc.wordCount, "word") : ""].filter(Boolean).join(", ")],
    ["Reading", facts.failed || facts.line],
    ["Last read", ago(doc.lastReadAt)],
    ["Added", dayText(doc.createdAt)],
    ["Without a connection", copy?.complete ? `Opens: ${megabytes(copy.bytes)} on this device` : "Opened once, it is kept on this device"],
  ];
  return (
    <Sheet open={open} onClose={onClose} title="Details" width={460}>
      <Rows>
        {rows
          .filter(([, v]) => v)
          .map(([k, v]) => (
            <View key={k} accessible style={{ paddingVertical: 10 }}>
              <T as="note">{k}</T>
              <T>{v}</T>
            </View>
          ))}
      </Rows>
    </Sheet>
  );
}

function Delete({ open, onClose, docs, onDeleted }) {
  const dispatch = useDispatch();
  const [busy, setBusy] = useState(false);
  const one = docs.length === 1;
  const go = async () => {
    setBusy(true);
    let failed = null;
    let gone = 0;
    for (const doc of docs) {
      try {
        await deleteDocument(doc.id);
      } catch (e) {
        if (e.status !== 404) {
          failed = e;
          break; // the others would fail the same way
        }
      }
      if (openNow()?.id === doc.id) openNow().stop();
      dispatch(removeDocument(doc.id));
      dispatch(forgetAnswers(doc.id));
      dispatch(clearDeck(doc.id));
      forgetDocument(doc.id);
      gone += 1;
    }
    setBusy(false);
    if (failed) Toast.show({ type: "error", text1: gone ? `${gone} of ${docs.length} deleted` : "Nothing was deleted", text2: failed.message });
    else Toast.show({ text1: one ? `“${docs[0].title}” is deleted` : `${counted(docs.length, "document")} are deleted` });
    onClose();
    onDeleted();
  };
  return (
    <Sheet
      open={open}
      onClose={onClose}
      title={one ? "Delete this document?" : `Delete ${docs.length} documents?`}
      width={420}
      footer={
        <>
          <Button label="Delete" busy={busy} onPress={go} />
          <Button kind="quiet" label="Keep" onPress={onClose} />
        </>
      }
    >
      {one ? <T as="strong">{docs[0].title}</T> : null}
      <T>It goes from all your devices, with its highlights and notes on the page. Your own notes about it stay.</T>
    </Sheet>
  );
}

/** Mark as finished, or as unread. */
export const placeFor = (doc) => (isFinished(doc) ? { progress: 0, lastWordIndex: 0, lastPage: 0 } : { progress: 1 });
