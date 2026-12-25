// What the reader does for the whole app, from its start (AppProviders):
//   · places, bookmarks and highlights from a time without a connection, of
//     documents that aren't open now, are sent as soon as the server is there
//     (the open one looks after itself);
//   · after a sign-out no copy of a document stays on the phone.
import { mergeAnnotations } from "../reader-core/index";
import { saveProgress } from "../services/network";
import { appStore } from "../store";
import { getApiStatus, subscribeApi } from "../store/ApiLink";
import { exchange } from "./marks";
import { removeCopies, saveMarks, savePlace, unsent } from "./offline";
import { openNow } from "./session";

let sending = null;

async function sendAll() {
  const { places, marks } = await unsent();
  // The document was deleted meanwhile: nobody waits for this any more.
  const gone = (error) => {
    if (error.status !== 404) throw error;
  };
  for (const p of places) {
    if (openNow()?.id === p.id) continue;
    // `at` says when: a newer place from another device stays.
    if (p.body) await saveProgress(p.id, { ...p.body, at: p.at }).catch(gone);
    await savePlace({ ...p, unsent: false });
  }
  for (const m of marks) {
    if (openNow()?.id === m.id) continue;
    const r = await exchange(m.id, m.items, new Set(m.dirty)).catch(gone);
    await saveMarks({ id: m.id, items: r ? mergeAnnotations(m.items, r.answer) : m.items, dirty: [] });
  }
}

export function sendUnsent() {
  sending ??= sendAll()
    .catch(() => {}) // no connection still: the next time
    .finally(() => {
      sending = null;
    });
  return sending;
}

export function startReading() {
  let was = appStore.getState().auth;
  let up = getApiStatus().state;
  const here = () => appStore.getState().auth.userId && getApiStatus().state === "ok";
  const offs = [
    appStore.subscribe(() => {
      const now = appStore.getState().auth;
      if (now === was) return;
      if (was.loggedIn && now.loggedIn === false) {
        openNow()?.stop();
        removeCopies();
      } else if (now.userId && !was.userId && here()) sendUnsent();
      was = now;
    }),
    subscribeApi(({ state }) => {
      const back = state === "ok" && up !== "ok";
      up = state;
      if (back && here()) sendUnsent();
    }),
  ];
  return () => offs.forEach((off) => off());
}
