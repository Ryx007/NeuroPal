import AsyncStorage from "@react-native-async-storage/async-storage";
import { useFocusEffect } from "@react-navigation/native";
import { useCallback, useEffect, useState, useSyncExternalStore } from "react";
import { AppState } from "react-native";
import { useSelector } from "react-redux";

import { savedDocuments } from "../../reader/offline";
import { isPreparing } from "../../reader/words";
import { listDocuments } from "../../services/network";
import { appStore } from "../../store";
import { getApiStatus } from "../../store/ApiLink";
import { setDocuments } from "../../store/slices/librarySlice";

// The library's list: asked for when the library is opened, and again while
// something is being prepared and somebody looks, the next request only after
// the last one's answer.

const POLL_MS = 3000;
let asking = null;

/** Asks the server for the list; resolves to null or to what went wrong. One at a time. */
export function refreshLibrary() {
  asking ??= listDocuments()
    .then(
      (list) => {
        if (Array.isArray(list)) appStore.dispatch(setDocuments(list));
        return null;
      },
      (error) => error
    )
    .finally(() => {
      asking = null;
    });
  return asking;
}

export function useRefresh() {
  const [error, setError] = useState(null);
  const refresh = useCallback(() => refreshLibrary().then(setError), []);
  useFocusEffect(
    useCallback(() => {
      refresh();
    }, [refresh])
  );
  const preparing = useSelector((s) => s.library.docs.some(isPreparing));
  useFocusEffect(
    useCallback(() => {
      if (!preparing) return undefined;
      let here = true;
      let timer = null;
      const next = () => {
        timer = setTimeout(async () => {
          // A server that is down is asked again by whoever finds it (OfflineLine).
          if (AppState.currentState !== "background" && getApiStatus().state !== "down") await refresh();
          if (here) next();
        }, POLL_MS);
      };
      next();
      return () => {
        here = false;
        clearTimeout(timer);
      };
    }, [preparing, refresh])
  );
  return { error, refresh };
}

/** Which documents open without a connection: id → true, or "pinned" when the person asked for it. */
export function useSaved() {
  const [saved, setSaved] = useState({});
  const look = useCallback(
    () =>
      savedDocuments().then((list) => {
        const next = Object.fromEntries(list.filter((d) => d.complete).map((d) => [d.id, d.pinned ? "pinned" : true]));
        setSaved((was) => (JSON.stringify(was) === JSON.stringify(next) ? was : next));
      }),
    []
  );
  useFocusEffect(
    useCallback(() => {
      look();
    }, [look])
  );
  return [saved, look];
}

// ---- how it is shown, on this device ------------------------------------------------

const VIEW_KEY = "np.library.view.v1";
let view = { sort: "read", covers: true };
const listeners = new Set();
let loaded = false;
export function setView(patch) {
  view = { ...view, ...patch };
  listeners.forEach((fn) => fn());
  AsyncStorage.setItem(VIEW_KEY, JSON.stringify(view)).catch(() => {});
}
const subscribe = (fn) => {
  listeners.add(fn);
  return () => listeners.delete(fn);
};
export function useView() {
  useEffect(() => {
    if (loaded) return;
    loaded = true;
    AsyncStorage.getItem(VIEW_KEY)
      .then((text) => {
        const { sort, covers } = JSON.parse(text || "{}");
        view = { sort: SORTS.some((s) => s.value === sort) ? sort : view.sort, covers: covers !== false };
        listeners.forEach((fn) => fn());
      })
      .catch(() => {});
  }, []);
  const get = () => view;
  return useSyncExternalStore(subscribe, get, get);
}

// ---- which, and in which order --------------------------------------------------------

const read = (d) => d.readingProgress || 0;
export const isFinished = (d) => read(d) >= 0.995;

export const FILTERS = [
  { value: "all", label: "All", match: () => true },
  { value: "reading", label: "Reading", match: (d) => read(d) > 0 && !isFinished(d) },
  { value: "unread", label: "Unread", match: (d) => read(d) === 0 },
  { value: "finished", label: "Finished", match: isFinished },
  { value: "pdf", label: "PDF", match: (d) => ["pdf", "arxiv", "djvu"].includes(d.type) },
  { value: "epub", label: "EPUB", match: (d) => d.type === "epub" },
  { value: "notes", label: "Notes", match: (d) => d.type === "md" || d.type === "txt" },
];
export const SORTS = [
  { value: "read", label: "Last read" },
  { value: "added", label: "Last added" },
  { value: "title", label: "Title" },
  { value: "author", label: "Author" },
];

const time = (iso) => Date.parse(iso || "") || 0;
const byText = (a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" });
const first = (d) => d.meta?.authors?.[0] || "";
export const ORDER = {
  read: (a, b) => time(b.lastReadAt) - time(a.lastReadAt) || time(b.createdAt) - time(a.createdAt),
  added: (a, b) => time(b.createdAt) - time(a.createdAt),
  title: (a, b) => byText(a.title, b.title),
  // Without an author: after the others.
  author: (a, b) => Number(!first(a)) - Number(!first(b)) || byText(first(a), first(b)) || byText(a.title, b.title),
};
