import * as DocumentPicker from "expo-document-picker";
import { useFocusEffect, useNavigation, useScrollToTop } from "@react-navigation/native";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { BackHandler, FlatList, Pressable, StyleSheet, View } from "react-native";
import { useSafeAreaInsets } from "react-native-safe-area-context";
import { useDispatch, useSelector } from "react-redux";

import { CoverItem, RowItem } from "../components/library/DocItem";
import { DocCover } from "../components/library/DocCover";
import { DocSheets, placeFor } from "../components/library/DocSheets";
import { FILTERS, isFinished, ORDER, setView, SORTS, useRefresh, useSaved, useView } from "../components/library/library";
import { PaperSearch } from "../components/library/PaperSearch";
import { SourceEditor } from "../components/library/SourceEditor";
import { addFiles, KINDS_IN_WORDS, restoreUploads, retryUpload, stopUpload, useUploads } from "../components/library/uploads";
import { Button, Choices, Empty, Field, Icon, IconButton, Panel, Progress, Row, Rows, T, withAlpha } from "../components/primitives";
import { Sheet } from "../components/Sheet";
import Toast from "../components/toast";
import { searchQuery, searchWord } from "../reader-core/index";
import { keepNow } from "../reader/keep";
import { removeDocument as removeCopy } from "../reader/offline";
import { counted, docFacts, percent } from "../reader/words";
import { announce } from "../services/announce";
import { reingestDocument, saveProgress } from "../services/network";
import { selectResumeDocument } from "../store/selectors";
import { updateDocument } from "../store/slices/librarySlice";
import { useLayout } from "../theme/layout";
import { usePalette } from "../theme/ThemeProvider";

// The library: going on where you stopped, then every document as a cover or a
// row. Searching, sorting and filtering happen here, on the list that is already
// on the screen, so they work without a connection too.

const GAP = 20;
const WIDEST = 1200;

/** Every word that was typed is in the title or an author, accents aside. */
function matches(doc, words) {
  if (!words.length) return true;
  const hay = [doc.title, doc.subtitle, ...(doc.meta?.authors || [])].join(" ").split(/\s+/).map(searchWord).join(" ");
  return words.every((w) => hay.includes(w));
}

export function LibraryScreen() {
  const palette = usePalette();
  const navigation = useNavigation();
  const dispatch = useDispatch();
  const insets = useSafeAreaInsets();
  const { phone, edge, short } = useLayout();
  const docs = useSelector((s) => s.library.docs);
  const wpm = useSelector((s) => s.ui.wpm);
  const resume = useSelector(selectResumeDocument);
  const { error, refresh } = useRefresh();
  const { sort, covers } = useView();
  const [saved, lookSaved] = useSaved();
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState("all");
  const [ask, setAsk] = useState(null); // the sheet of a document (DocSheets)
  const [sheet, setSheet] = useState(null); // "add" | "papers" | "show"
  const [editing, setEditing] = useState(null);
  const [chosen, setChosen] = useState(null); // choosing several: { id: true }
  const [width, setWidth] = useState(0);
  const list = useRef(null);
  useScrollToTop(list);
  useEffect(() => {
    restoreUploads();
  }, []);
  const choosing = Boolean(chosen);
  useFocusEffect(
    useCallback(() => {
      if (!choosing) return undefined;
      const sub = BackHandler.addEventListener("hardwareBackPress", () => {
        setChosen(null);
        return true;
      });
      return () => sub.remove();
    }, [choosing])
  );

  const sides = { paddingLeft: Math.max(edge, phone ? insets.left : 0), paddingRight: Math.max(edge, insets.right) };
  const inside = Math.min(WIDEST, Math.max(0, width - sides.paddingLeft - sides.paddingRight));
  const columns = !covers ? (inside >= 900 ? 2 : 1) : inside < 480 ? 2 : Math.floor((inside + GAP) / (166 + GAP));
  const itemWidth = Math.floor((inside - GAP * (columns - 1)) / columns);

  const visible = useMemo(() => {
    const words = searchQuery(query);
    const { match } = FILTERS.find((f) => f.value === filter);
    return docs.filter((d) => match(d) && matches(d, words)).sort(ORDER[sort]);
  }, [docs, query, filter, sort]);

  // ---- what can be done ------------------------------------------------------------

  const act = useCallback(
    async (doc, action) => {
      if (action === "open") navigation.navigate("Reader", { id: doc.id });
      else if (action === "listen") navigation.navigate("Reader", { id: doc.id, listen: true });
      else if (action === "ask") navigation.navigate("Reader", { id: doc.id, ask: true });
      else if (action === "edit") setEditing(doc);
      else {
        try {
          if (action === "retry") {
            dispatch(updateDocument({ id: doc.id, status: "pending", progress: 0, ingestError: null }));
            await reingestDocument(doc.id);
            announce(`Preparing “${doc.title}” again.`);
          } else if (action === "finished") {
            const place = placeFor(doc);
            dispatch(updateDocument({ id: doc.id, readingProgress: place.progress }));
            await saveProgress(doc.id, { ...place, at: new Date().toISOString() });
            announce(place.progress ? "Marked as finished." : "Marked as unread.");
          } else if (action === "keep") {
            if (saved[doc.id] === "pinned") await removeCopy(doc.id);
            else {
              Toast.show({ text1: "Saving it on this device…", text2: doc.title });
              const all = await keepNow(doc);
              if (all !== null) Toast.show(all ? { type: "success", text1: "It opens without a connection now", text2: doc.title } : { type: "error", text1: "There isn’t room to keep all of it", text2: doc.title });
            }
            lookSaved();
          }
        } catch (e) {
          Toast.show({ type: "error", text1: e.message });
          refresh();
        }
      }
    },
    [navigation, dispatch, saved, lookSaved, refresh]
  );
  const open = useCallback((doc) => (doc.status === "failed" ? setAsk({ what: "menu", docs: [doc] }) : act(doc, "open")), [act]);
  const menu = useCallback((doc) => setAsk({ what: "menu", docs: [doc] }), []);
  const retry = useCallback((doc) => act(doc, "retry"), [act]);
  const choose = useCallback((id) => setChosen((was) => ({ ...was, [id]: !was?.[id] })), []);

  const pick = async () => {
    setSheet(null);
    let result;
    try {
      // By every type: Android's file apps often don't know .md or .djvu.
      result = await DocumentPicker.getDocumentAsync({ type: "*/*", copyToCacheDirectory: true, multiple: true });
    } catch {
      Toast.show({ type: "error", text1: "The file couldn’t be opened", text2: "Try it from another file app." });
      return;
    }
    if (result.canceled) return;
    const { wrong, twice } = addFiles(result.assets);
    setQuery("");
    setFilter("all");
    if (wrong.length) Toast.show({ type: "error", text1: `“${wrong[0]}”${wrong.length > 1 ? ` and ${wrong.length - 1} more` : ""} can’t be read`, text2: `Files can be ${KINDS_IN_WORDS}.` });
    else if (twice.length) Toast.show({ text1: `“${twice[0]}” is already on its way` });
  };

  // ---- the page ----------------------------------------------------------------------

  const plain = !query.trim() && filter === "all" && !chosen;
  const picked = chosen ? visible.filter((d) => chosen[d.id]) : [];
  const shownAs = FILTERS.find((f) => f.value === filter).label;

  const header = (
    <View>
      <View style={{ flexDirection: "row", alignItems: "center", gap: 8, minHeight: 48 }}>
        <T as={short ? "section" : "page"} style={{ flex: 1 }}>
          Library
        </T>
        <Button icon="add" label="Add" onPress={() => setSheet("add")} kind={plain && resume ? "quiet" : "main"} />
      </View>
      {docs.length ? (
        <>
          <Field
            label="Search your library"
            hideLabel
            placeholder="Title or author"
            value={query}
            onChangeText={setQuery}
            returnKeyType="search"
            autoCorrect={false}
            style={{ marginTop: 12 }}
            trailing={query ? <IconButton icon="close" size={20} label="Clear the search" onPress={() => setQuery("")} /> : <View style={{ width: 48, alignItems: "center" }}>{<Icon name="search" />}</View>}
          />
          <View style={{ flexDirection: "row", flexWrap: "wrap", alignItems: "center", marginTop: 4, marginHorizontal: -12 }}>
            <Pressable
              onPress={() => setSheet("show")}
              accessibilityRole="button"
              accessibilityLabel={`Showing ${shownAs.toLowerCase()}, by ${SORTS.find((s) => s.value === sort).label.toLowerCase()}`}
              accessibilityHint="Choose what is shown and in which order"
              style={({ pressed }) => ({ flexShrink: 1, flexDirection: "row", alignItems: "center", gap: 4, minHeight: 48, paddingHorizontal: 12, borderRadius: 12, backgroundColor: pressed ? withAlpha(palette.onSurface, 0.07) : "transparent" })}
            >
              <T as="label" style={{ flexShrink: 1 }}>{`${shownAs}, by ${SORTS.find((s) => s.value === sort).label.toLowerCase()}`}</T>
              <Icon name="expand-more" size={20} />
            </Pressable>
            <View style={{ flexGrow: 1 }} />
            <IconButton icon={covers ? "view-list" : "grid-view"} label={covers ? "Show as a list" : "Show as covers"} onPress={() => setView({ covers: !covers })} />
            <Button kind="plain" label={chosen ? "Done" : "Select"} onPress={() => setChosen(chosen ? null : {})} style={{ marginLeft: 8, marginRight: 8 }} />
          </View>
        </>
      ) : null}
      <Uploads />
      {plain && resume ? <Continue doc={resume} wpm={wpm} wide={inside >= 640} onAction={act} /> : null}
      {docs.length && !plain ? (
        <T as="section" style={{ marginTop: 16, marginBottom: 12 }}>
          {counted(visible.length, "document")}
        </T>
      ) : (
        <View style={{ height: 20 }} />
      )}
    </View>
  );

  const nothing = docs.length ? (
    <Empty action={{ label: "Show everything", kind: "quiet", onPress: () => (setQuery(""), setFilter("all")) }}>Nothing here fits that.</Empty>
  ) : error ? (
    <Empty action={{ label: "Try again", kind: "quiet", icon: "refresh", onPress: refresh }}>{error.message}</Empty>
  ) : (
    <Empty>{`Add a paper or a book, and read it or have it read to you. Files can be ${KINDS_IN_WORDS}.`}</Empty>
  );

  const item = { wpm, onOpen: open, onMenu: menu, onChoose: choose, onRetry: retry };
  return (
    <View style={{ flex: 1, backgroundColor: palette.surface }} onLayout={(e) => setWidth(e.nativeEvent.layout.width)}>
      {width ? (
        <FlatList
          ref={list}
          key={`${covers} ${columns}`}
          data={visible}
          keyExtractor={(d) => d.id}
          numColumns={columns}
          columnWrapperStyle={columns > 1 ? { gap: GAP } : undefined}
          ItemSeparatorComponent={() => <View style={{ height: covers ? 16 : 4 }} />}
          renderItem={({ item: d }) => {
            const props = { ...item, doc: d, saved: saved[d.id], chosen: chosen ? Boolean(chosen[d.id]) : null };
            return covers ? (
              <CoverItem {...props} width={itemWidth} />
            ) : (
              <View style={{ width: itemWidth }}>
                <RowItem {...props} />
              </View>
            );
          }}
          ListHeaderComponent={header}
          ListEmptyComponent={nothing}
          initialNumToRender={12}
          windowSize={7}
          keyboardShouldPersistTaps="handled"
          contentContainerStyle={{ width: inside + sides.paddingLeft + sides.paddingRight, alignSelf: "center", ...sides, paddingTop: insets.top + (short ? 4 : 16), paddingBottom: 40 }}
        />
      ) : null}
      {chosen ? (
        // Always in reach, however far down the last one was chosen.
        <View accessibilityLabel="Chosen documents" style={{ ...sides, paddingVertical: 8, flexDirection: "row", flexWrap: "wrap", alignItems: "center", columnGap: 12, backgroundColor: palette.surfaceContainer, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: withAlpha(palette.outline, 0.6) }}>
          <T accessibilityLiveRegion="polite" style={{ flexGrow: 1 }}>{`${picked.length} chosen`}</T>
          <Button
            kind="quiet"
            icon="done-all"
            label="Finished"
            accessibilityLabel="Mark as finished"
            disabled={!picked.length}
            onPress={() => {
              picked.filter((d) => !isFinished(d)).forEach((d) => act(d, "finished"));
              setChosen(null);
            }}
          />
          <Button kind="quiet" icon="delete-outline" label="Delete" disabled={!picked.length} onPress={() => setAsk({ what: "delete", docs: picked })} />
        </View>
      ) : null}
      {insets.top ? <View pointerEvents="none" style={{ position: "absolute", top: 0, left: 0, right: 0, height: insets.top, backgroundColor: palette.surface }} /> : null}

      <Sheet open={sheet === "add"} onClose={() => setSheet(null)} title="Add to your library" width={420}>
        <Rows>
          <Row icon="upload-file" title="Files from this device" note={`${KINDS_IN_WORDS}`} onPress={pick} />
          <Row icon="travel-explore" title="Find a paper" note="arXiv and Semantic Scholar" onPress={() => setSheet("papers")} />
        </Rows>
      </Sheet>
      <Sheet open={sheet === "papers"} onClose={() => setSheet(null)} title="Find a paper">
        <PaperSearch
          onAdded={() => {
            setSheet(null);
            setQuery("");
            setFilter("all");
          }}
        />
      </Sheet>
      <Sheet open={sheet === "show"} onClose={() => setSheet(null)} title="What is shown" width={460}>
        <View style={{ gap: 24 }}>
          <Choices label="Show" value={filter} options={FILTERS} onChange={setFilter} />
          <Choices label="Order" value={sort} options={SORTS} onChange={(v) => setView({ sort: v })} />
        </View>
      </Sheet>
      <DocSheets ask={ask} wpm={wpm} saved={ask ? saved[ask.docs[0].id] : undefined} onAsk={setAsk} onAction={act} onDeleted={() => setChosen(null)} />
      {editing ? <SourceEditor doc={editing} onClose={() => setEditing(null)} /> : null}
    </View>
  );
}

/** Going on where you stopped: the one thing to do next here. */
function Continue({ doc, wpm, wide, onAction }) {
  const { phone, short, big } = useLayout();
  const { author, line, read } = docFacts(doc, wpm);
  // With room beside the words the buttons stand there, and more of the library is on the screen.
  const beside = wide && !big;
  const buttons = (
    <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 12, ...(beside ? { alignSelf: "center" } : { marginTop: 16 }) }}>
      <Button icon="menu-book" label="Read" accessibilityLabel={`Go on reading ${doc.title}`} onPress={() => onAction(doc, "open")} />
      <Button kind="quiet" icon="headphones" label="Listen" accessibilityLabel={`Listen to ${doc.title}`} onPress={() => onAction(doc, "listen")} />
    </View>
  );
  return (
    <Panel style={{ marginTop: 12 }}>
      <View style={{ flexDirection: "row", gap: beside ? 24 : 16 }}>
        <Pressable onPress={() => onAction(doc, "open")} accessible={false} tabIndex={-1} importantForAccessibility="no-hide-descendants">
          <DocCover doc={doc} width={short ? 72 : phone ? 88 : 104} />
        </Pressable>
        <View style={{ flex: 1, justifyContent: beside ? "center" : "flex-start" }}>
          <T as="section" numberOfLines={big ? 5 : 3}>
            {doc.title}
          </T>
          {author ? (
            <T as="note" numberOfLines={1}>
              {author}
            </T>
          ) : null}
          {doc.chapterTitle ? (
            <T as="note" numberOfLines={2} style={{ marginTop: 6 }}>
              {doc.chapterTitle}
            </T>
          ) : null}
          <T as="label" style={{ marginTop: 6 }}>
            {line}
          </T>
          <Progress value={read} style={{ marginTop: 8 }} />
        </View>
        {beside ? buttons : null}
      </View>
      {beside ? null : buttons}
    </Panel>
  );
}

/** Files on their way, and those that didn't arrive. */
function Uploads() {
  const items = useUploads();
  if (!items.length) return null;
  return (
    <Rows style={{ marginTop: 12 }}>
      {items.map((i) => {
        const failed = i.state === "failed";
        const said = failed ? i.error : i.state === "waiting" ? "Waiting" : i.progress >= 1 ? "Arrived, one moment…" : `Uploading ${percent(i.progress)}`;
        return (
          <View key={i.key} style={{ flexDirection: "row", alignItems: "center", gap: 8, paddingVertical: 8 }}>
            <View style={{ flex: 1 }}>
              <T as="strong" numberOfLines={1}>
                {i.asset.name}
              </T>
              <T as="note" tone={failed ? "error" : "dim"}>
                {said}
              </T>
              {failed ? null : <Progress value={i.progress} label={`Uploading ${i.asset.name}`} style={{ marginTop: 6 }} />}
            </View>
            {failed ? <IconButton icon="refresh" label={`Try again: ${i.asset.name}`} onPress={() => retryUpload(i.key)} /> : null}
            <IconButton icon="close" label={`${failed ? "Forget" : "Stop"} ${i.asset.name}`} onPress={() => stopUpload(i.key)} />
          </View>
        );
      })}
    </Rows>
  );
}
