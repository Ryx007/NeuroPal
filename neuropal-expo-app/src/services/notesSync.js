// Carries notes to the server and brings the server's here (the rules about who
// wins are in store/slices/notesSlice.js).
//
//   · One save per note at a time; what was written meanwhile goes after it.
//   · A save waits for a short rest in the writing. Leaving the note or the app
//     sends at once: flushNotes().
//   · No connection, a server in trouble: the note stays dirty and is tried
//     again after 5 s, 30 s and then every 5 minutes, and whenever the server is
//     back, the app comes to the front or Notes opens.
//   · A first save without an answer may have arrived: the list is read before
//     the note is sent again, so it never exists twice.
//   · A save says which version it was written on. When another device saved since,
//     the server takes nothing (409); the list brings that version and both stay.
import { AppState } from "react-native";

import { apiConfigured, getApiStatus, isCurrentSession401, subscribeApi } from "../store/ApiLink";
import { adoptNotes, contentKey, noteContent, noteDeleted, noteRefused, noteSaved, notesListFailed, noteUnanswered, noteUnknownThere } from "../store/slices/notesSlice";
import { USE_MOCK, apiClient } from "./network";

const REST_MS = 1200;
const RETRY_MS = [5000, 30000, 5 * 60 * 1000];
const UNDO_MS = 6500; // a deletion waits as long as Undo is offered
const TIMEOUT_MS = 60000; // pages of ink on a slow connection
const LIST_AGE_MS = 60000; // coming to the front asks again after this

let live = null; // the running loop (one per app)

export function startNotesSync(store) {
  if (live || USE_MOCK || !apiConfigured) return () => {};

  let order = 0; // counts the saves confirmed; a list remembers where it stood
  let person = null; // whose notes these are; answers for anyone else are dropped
  let listing = null;
  let listedAt = 0;
  let rest = null;
  let retry = null;
  let failures = 0;
  const out = new Set(); // ids with a request on its way
  const hurry = new Set(); // …and wanted again as soon as it is back

  const state = () => store.getState();
  const account = () => (state().auth.loggedIn === true && state().auth.userId ? state().auth.userId : null);
  const canSend = () => account() !== null && state().notes.ready;
  const noteOf = (id) => state().notes.items.find((n) => n.id === id);
  const waiting = (n) => n.dirty && !n.unsure && !n.problem;

  const tryAgain = () => {
    clearTimeout(retry);
    retry = setTimeout(() => sendAll(), RETRY_MS[Math.min(failures, RETRY_MS.length - 1)]);
    failures += 1;
  };
  const afterRest = () => {
    clearTimeout(rest);
    rest = setTimeout(() => sendAll(), REST_MS);
  };

  async function send(id, now) {
    if (out.has(id)) {
      if (now) hurry.add(id);
      return;
    }
    let note = noteOf(id);
    if (!note || !waiting(note) || !canSend()) return;
    const who = account();
    out.add(id);
    let answered = false;
    try {
      if (!note._id && note.sentKey) {
        // Did it arrive after all? Without the list there is no telling.
        const read = await list();
        if (account() !== who) return;
        if (!read) return void tryAgain();
        note = noteOf(id);
        if (!note || !waiting(note)) return;
      }
      const body = { ...noteContent(note), anchor: note.anchor || undefined };
      const { data } = note._id
        ? await apiClient.put(`notes/${note._id}`, { ...body, base: note.serverAt || undefined }, { timeout: TIMEOUT_MS })
        : await apiClient.post("notes", { ...body, clientId: note.id }, { timeout: TIMEOUT_MS });
      if (account() !== who) return;
      if (!data?._id) throw new Error("The server's answer wasn't a note");
      failures = 0;
      answered = true;
      store.dispatch(noteSaved({ id, rev: note.rev, server: { _id: data._id, updatedAt: data.updatedAt }, order: (order += 1) }));
    } catch (error) {
      if (account() !== who) return;
      const status = error?.response?.status;
      if (status === 404 && note._id) {
        answered = true;
        store.dispatch(noteUnknownThere(id));
      } else if (status === 409 && note._id) {
        answered = await list();
        if (account() !== who) return;
        if (!answered) tryAgain();
      } else if (status === 413 || status === 400 || status === 422) {
        store.dispatch(noteRefused({ id, rev: note.rev, problem: status === 413 ? "too-big" : "refused" }));
      } else if (status !== 401) {
        if (!status) store.dispatch(noteUnanswered({ id, key: contentKey(note) }));
        tryAgain();
      }
    } finally {
      out.delete(id);
      const soon = hurry.delete(id);
      const left = noteOf(id);
      if (answered && left && waiting(left)) {
        if (soon) send(id);
        else afterRest();
      }
    }
  }

  async function erase({ _id, at }, now) {
    if (out.has(_id) || !canSend()) return;
    const left = at + UNDO_MS - Date.now();
    if (left > 0 && !now) {
      setTimeout(() => {
        const still = state().notes.gone.find((g) => g._id === _id);
        if (still) erase(still, true);
      }, left);
      return;
    }
    const who = account();
    out.add(_id);
    try {
      await apiClient.delete(`notes/${_id}`);
      if (account() === who) store.dispatch(noteDeleted(_id));
    } catch (error) {
      if (account() !== who) return;
      const status = error?.response?.status;
      if (status === 404) store.dispatch(noteDeleted(_id));
      else if (status !== 401) tryAgain();
    } finally {
      out.delete(_id);
    }
  }

  // `now`: don't wait for a save that is on its way; `leaving`: nor for Undo.
  function sendAll({ now = false, leaving = false } = {}) {
    clearTimeout(rest);
    clearTimeout(retry);
    const { items, gone } = state().notes;
    return Promise.all([...items.filter(waiting).map((n) => send(n.id, now)), ...gone.map((g) => erase(g, leaving))]);
  }

  // The server's list → true when it came. Calls at the same time share one request.
  function list() {
    if (!canSend()) return Promise.resolve(false);
    listing ??= (async () => {
      const who = account();
      const asked = order;
      try {
        const { data } = await apiClient.get("notes", { timeout: TIMEOUT_MS });
        if (account() !== who || !Array.isArray(data)) return false;
        store.dispatch(adoptNotes({ list: data, order: asked }));
        listedAt = Date.now();
        return true;
      } catch (error) {
        const stale = error?.response?.status === 401 && !(await isCurrentSession401(error).catch(() => true));
        if (account() === who && !stale) store.dispatch(notesListFailed(error?.response ? "server" : "offline"));
        return false;
      } finally {
        listing = null;
      }
    })();
    return listing;
  }

  const refresh = () => list().then(() => sendAll());

  let seen = state().notes;
  const offStore = store.subscribe(() => {
    const notes = state().notes;
    const before = seen;
    seen = notes;
    const who = account();
    if (who !== person || (notes.ready && !before.ready)) {
      person = who;
      failures = 0;
      if (canSend()) refresh();
    }
    if (notes === before) return;
    if (notes.gone !== before.gone) notes.gone.forEach((g) => !before.gone.includes(g) && erase(g));
    if (notes.items !== before.items && notes.items.some((n) => waiting(n) && !out.has(n.id))) afterRest();
  });
  const app = AppState.addEventListener("change", (next) => {
    if (next !== "active") sendAll({ now: true, leaving: true });
    else if (Date.now() - listedAt > LIST_AGE_MS) refresh(); // written on another device meanwhile
    else sendAll();
  });
  let up = getApiStatus().state;
  const offApi = subscribeApi((s) => {
    if (s.state === "checking") return;
    if (s.state === "ok" && up === "down") refresh();
    up = s.state;
  });

  person = account();
  if (canSend()) refresh();

  live = { sendAll, refresh };
  return () => {
    live = null;
    clearTimeout(rest);
    clearTimeout(retry);
    offStore();
    app.remove();
    offApi();
  };
}

/** Notes opened: what the server has, then what it doesn't have yet. */
export function refreshNotes() {
  return live ? live.refresh() : Promise.resolve();
}

/** Leaving a note: what isn't on the server yet goes now. */
export function flushNotes() {
  return live ? live.sendAll({ now: true }) : Promise.resolve();
}
