// What the reader does for the whole app, from its start (AppProviders):
//   · places, bookmarks and highlights from a time without a connection, of
//     documents that aren't open now, are sent as soon as the server is there
//     (the open one looks after itself);
//   · after a sign-out no copy of a document stays on the phone, and nothing of
//     the last account in memory;
//   · the one voice that older versions had goes on reading its own language.
import { mergeAnnotations, packPosition } from "../reader-core/index";
import { placeFromSession, placeMayGo } from "../reader-core/place";
import { getProgress, saveProgress } from "../services/network";
import { listVoices } from "../services/tts";
import { appStore } from "../store";
import { getApiStatus, subscribeApi } from "../store/ApiLink";
import { pickVoice } from "../store/slices/uiSlice";
import { forgetCovers } from "../components/library/covers";
import { forgetUploads } from "../components/library/uploads";
import { exchange } from "./marks";
import { removeCopies, saveMarks, savePlace, unsent } from "./offline";
import { endCopying, oneAtATime } from "./person";
import { openNow } from "./session";
import { forgetStudy } from "./study";

async function sendAll(same) {
  const { places, marks } = await unsent();
  // The document was deleted meanwhile: nobody waits for this any more.
  const gone = (error) => {
    if (error.status !== 404) throw error;
  };
  // What the server doesn't take doesn't hold up the others; without an answer
  // none of them can go.
  const each = async (list, send) => {
    for (const one of list) {
      if (openNow()?.id === one.id) continue;
      try {
        await send(one);
      } catch (error) {
        if (error.offline || error.status === 401 || !(error.status > 0)) throw error;
      }
      if (!same()) return;
    }
  };
  await each(places, async (p) => {
    if (p.body) {
      // Read on elsewhere while this phone was offline: it waits until the
      // document is opened, where the person sees both places.
      const there = await getProgress(p.id).catch(gone);
      if (!same() || (there && !placeMayGo(p, placeFromSession(there, p.kind, packPosition)))) return;
      if (there !== undefined) await saveProgress(p.id, { ...p.body, at: p.at }).catch(gone);
    }
    if (same()) await savePlace({ ...p, unsent: false, heard: p.at });
  });
  await each(marks, async (m) => {
    const r = await exchange(m.id, m.items, new Set(m.dirty)).catch(gone);
    if (same()) await saveMarks({ id: m.id, items: r ? mergeAnnotations(m.items, r.answer) : m.items, dirty: [] });
  });
}

export const sendUnsent = oneAtATime((same) => sendAll(same).catch(() => {})); // no connection still: the next time

let asked = null;
async function moveOldVoice() {
  const { voiceId } = appStore.getState().ui;
  if (!voiceId || voiceId === asked) return;
  asked = voiceId;
  const voice = (await listVoices()).find((v) => v.identifier === voiceId);
  if (voice) appStore.dispatch(pickVoice({ lang: voice.language.slice(0, 2).toLowerCase(), id: voiceId }));
}

export function startReading() {
  let was = appStore.getState().auth;
  let up = getApiStatus().state;
  const here = () => appStore.getState().auth.userId && getApiStatus().state === "ok";
  const offs = [
    appStore.subscribe(() => {
      moveOldVoice(); // the settings of an account that was left arrive with it
      const now = appStore.getState().auth;
      if (now === was) return;
      if (was.loggedIn && now.loggedIn === false) {
        openNow()?.stop();
        endCopying();
        removeCopies();
        forgetCovers();
        forgetStudy();
        forgetUploads();
      } else if (now.userId && !was.userId && here()) sendUnsent();
      was = now;
    }),
    subscribeApi(({ state }) => {
      const back = state === "ok" && up !== "ok";
      up = state;
      if (back && here()) sendUnsent();
    }),
  ];
  moveOldVoice();
  return () => offs.forEach((off) => off());
}
