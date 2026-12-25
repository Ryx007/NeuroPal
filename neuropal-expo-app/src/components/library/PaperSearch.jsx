import { useState } from "react";
import { Linking, View } from "react-native";

import { looksLikeOwnCrisis } from "../../services/crisis";
import { samePerson } from "../../reader/person";
import { importPaperApi, searchPapersApi } from "../../services/network";
import { appStore } from "../../store";
import { addDocument } from "../../store/slices/librarySlice";
import { CrisisAnswer } from "../calm/HelpLines";
import { Button, Choices, Field, IconButton, Rows, T } from "../primitives";
import Toast from "../toast";

// Papers from arXiv and Semantic Scholar. "Add" has the server fetch the PDF; it
// joins the library like any other document.

const SOURCES = [
  { value: "all", label: "Both" },
  { value: "arxiv", label: "arXiv" },
  { value: "scholar", label: "Semantic Scholar" },
];

export function PaperSearch({ onAdded }) {
  const [query, setQuery] = useState("");
  const [source, setSource] = useState("all");
  const [state, setState] = useState({ busy: false, results: null, error: null, crisis: false });
  const [adding, setAdding] = useState(null);

  const search = async () => {
    const q = query.trim();
    if (!q || state.busy) return;
    if (looksLikeOwnCrisis(q)) {
      setState({ busy: false, results: null, error: null, crisis: true });
      return;
    }
    setState((s) => ({ ...s, busy: true, error: null, crisis: false }));
    try {
      const { results = [], warnings = [] } = await searchPapersApi(q, source);
      setState({ busy: false, results, error: results.length ? null : warnings[0] || null, crisis: false });
    } catch (e) {
      setState({ busy: false, results: null, error: e.message, crisis: false });
    }
  };
  const add = async (paper) => {
    setAdding(paper.id);
    const same = samePerson();
    try {
      const doc = await importPaperApi(paper);
      if (!same()) return;
      appStore.dispatch(addDocument(doc));
      Toast.show({ type: "success", text1: "Added to your library", text2: paper.title });
      onAdded();
    } catch (e) {
      Toast.show({ type: "error", text1: "This paper wasn’t added", text2: e.message });
    }
    setAdding(null);
  };

  return (
    <View style={{ gap: 14 }}>
      <Field
        label="Title, author or subject"
        value={query}
        onChangeText={setQuery}
        onSubmitEditing={search}
        returnKeyType="search"
        autoCorrect={false}
        maxLength={300}
        trailing={<IconButton icon="search" label="Search for papers" disabled={!query.trim() || state.busy} onPress={search} />}
      />
      <Choices label="Where" value={source} options={SOURCES} onChange={setSource} />
      {state.crisis ? <CrisisAnswer /> : null}
      {state.busy ? <T accessibilityLiveRegion="polite">Searching…</T> : null}
      {state.error ? (
        <T accessibilityRole="alert" tone="error">
          {state.error}
        </T>
      ) : null}
      {state.results && !state.results.length && !state.error ? <T>No papers were found for that.</T> : null}
      <Rows>
        {(state.results || []).map((paper) => (
          <Paper key={`${paper.source} ${paper.id}`} paper={paper} busy={adding === paper.id} blocked={adding !== null} onAdd={() => add(paper)} />
        ))}
      </Rows>
    </View>
  );
}

function Paper({ paper, busy, blocked, onAdd }) {
  const { title, authors = [], year, venue, abstract, pdfUrl, url } = paper;
  const who = authors.slice(0, 3).join(", ") + (authors.length > 3 ? " and others" : "");
  return (
    <View style={{ paddingVertical: 14, gap: 4 }}>
      <T as="strong">{title}</T>
      <T as="note">{[who, year, venue].filter(Boolean).join(", ")}</T>
      {abstract ? (
        <T as="note" numberOfLines={3}>
          {abstract}
        </T>
      ) : null}
      <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", gap: 12, marginTop: 6 }}>
        {pdfUrl ? <Button kind="quiet" icon="add" label="Add" accessibilityLabel={`Add ${title}`} busy={busy} disabled={blocked && !busy} onPress={onAdd} /> : <T as="note">No free PDF</T>}
        {/^https?:\/\//.test(url || "") ? <Button kind="plain" label="Its web page" accessibilityLabel={`Open the web page of ${title}`} onPress={() => Linking.openURL(url).catch(() => {})} /> : null}
      </View>
    </View>
  );
}
