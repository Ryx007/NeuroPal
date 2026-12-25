// What stays on the phone: read at the start, written as it changes.
//
//   · Every part has its own entry and is read on its own. One that can't be
//     read costs nobody else anything, is never written over, and stays where it
//     is: from then on the part lives under the next name ("np.home.v2~2").
//   · Parts are compared by reference. Only what changed is written, after a
//     short pause, so a spoken word or a finger on a slider writes nothing.
//   · A write that fails is kept and tried again, and the app says so once.
//   · Notes are files, one each (Android can't read an entry over 2 MB back).
//   · Everything belongs to an account. Another one signing in finds its own
//     things, or none; what was here waits under its owner's name and comes back
//     with them (use()). What was made with no account joins the first one, and
//     so does what a home server without accounts knew.
import { allHere, startOver } from "./reducer";
import { hydrateFlashcards } from "./slices/flashcardsSlice";
import { hydrateFocus } from "./slices/focusSlice";
import { hydrateHome, joinDay, persistedHome, refreshDay } from "./slices/homeSlice";
import { hydrateLibrary } from "./slices/librarySlice";
import { hydrateLook } from "./slices/lookSlice";
import { hydrateNotes, notesMoveOn } from "./slices/notesSlice";
import { hydrateOnboarding } from "./slices/onboardingSlice";
import { hydratePal, persistedPal } from "./slices/palSlice";
import { hydrateReader } from "./slices/readerSlice";
import { hydrateReminders } from "./slices/remindersSlice";
import { hydrateUi } from "./slices/uiSlice";

const PAUSE_MS = 700; // after the last change
const LONGEST_MS = 4000; // but never later than this
const RETRY_MS = [5000, 30000, 2 * 60 * 1000];

const ACCOUNTS_KEY = "np.accounts.v1";
const OLD_NOTES_KEY = "np.notes.v1"; // version 4: every note in one entry

const without = (o, keys) => Object.fromEntries(Object.entries(o).filter(([k]) => !keys.includes(k)));

// name: what it is, in words the person would use.
export const PARTS = [
  { key: "np.ui.v3", name: "your settings", of: (s) => [s.ui], save: (s) => s.ui, load: hydrateUi },
  { key: "np.look.v1", name: "the look of the app", of: (s) => [s.look], save: (s) => s.look, load: hydrateLook },
  { key: "np.onboarding.v3", name: "your answers from the start", of: (s) => [s.onboarding], save: (s) => s.onboarding, load: hydrateOnboarding },
  { key: "np.home.v2", name: "your day", of: (s) => [s.home], save: (s) => persistedHome(s.home), load: hydrateHome },
  {
    key: "np.library.v2",
    name: "the list of your documents",
    of: (s) => [s.library.docs],
    // The contents, the page map and an EPUB's list of files are the reader's
    // business; older versions kept them here, up to 80 KB a book.
    save: (s) => ({ docs: s.library.docs.map((d) => without(d, ["toc", "pageMap", "epub"])) }),
    load: hydrateLibrary,
  },
  {
    key: "np.reader.v2",
    name: "your questions about documents and the reader’s settings",
    of: (s) => [s.reader.messages, s.reader.settings],
    save: (s) => ({ messages: s.reader.messages, settings: s.reader.settings }),
    load: hydrateReader,
  },
  { key: "np.focus.v1", name: "the focus timer", of: (s) => [s.focus], save: (s) => s.focus, load: hydrateFocus },
  { key: "np.reminders.v1", name: "your reminders", of: (s) => [s.reminders.items], save: (s) => ({ items: s.reminders.items }), load: hydrateReminders },
  { key: "np.flashcards.v1", name: "your flashcards", of: (s) => [s.flashcards.byDoc], save: (s) => ({ byDoc: s.flashcards.byDoc }), load: hydrateFlashcards },
  {
    key: "np.pal.v1",
    name: "your brain dump and Pal’s chat",
    of: ({ pal }) => [pal.dump, pal.dumpGone, pal.chat, pal.sit, pal.sits],
    save: (s) => persistedPal(s.pal),
    load: hydratePal,
  },
];

// The folders of files (services/fileStore.js) that belong to an account, each
// named folder + space: the notes, and what the reader keeps (src/reader/offline.js).
const FOLDERS = ["notes", "places", "marks", "documents", "covers"];

const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);

/**
 * @param {object} p
 *   store     the Redux store
 *   kv        AsyncStorage
 *   files     (folder) => fileStore(folder)
 *   tell      ({ kind: "unreadable", names } | { kind: "full" }) => void
 */
export function createPersistence({ store, kv, files, tell = () => {} }) {
  let people = { main: null, now: null, homeServer: false }; // see use()
  let space = ""; // "" = the main account's plain names, else "@<account>"; null = nobody's
  let slots = [];
  let notes = null; // { store, seen: Map(id → note), gone }
  let watching = false;
  let quiet = false; // loading: what arrives is not a change
  let timer = null;
  let firstChange = 0;
  let retryTimer = null;
  let failures = 0;
  let saidFull = false;

  // What still has to reach the phone, the newest content per name: { write, text? }.
  const outbox = new Map();
  let draining = null;

  // ---- reading -------------------------------------------------------------

  // A busy disk passes; an entry that is too big stays that way.
  async function readEntry(name) {
    for (const wait of [150, 600, 1500, null]) {
      try {
        return await kv.getItem(name);
      } catch (error) {
        if (wait === null || /too big|CursorWindow/i.test(String(error?.message))) throw error;
        await new Promise((resolve) => setTimeout(resolve, wait));
      }
    }
    return null;
  }

  // The newest place this part lives in: "key", or "key~2", "key~3"… once an
  // older one couldn't be read.
  function placeOf(base, names) {
    let n = 1;
    while (names.has(`${base}~${n + 1}`)) n += 1;
    return n;
  }
  const placeName = (base, n) => (n > 1 ? `${base}~${n}` : base);

  async function loadPart(part, names, lost) {
    const base = part.key + space;
    let n = placeOf(base, names);
    const slot = { part, place: placeName(base, n), text: null, refs: null };
    try {
      const text = outbox.get(slot.place)?.text ?? (await readEntry(slot.place));
      if (text !== null) {
        store.dispatch(part.load(JSON.parse(text)));
        slot.text = text;
      }
    } catch {
      n += 1;
      slot.place = placeName(base, n);
      lost.push(part.name);
    }
    return slot;
  }

  async function loadNotes(names, lost) {
    const folder = files(`notes${space}`);
    const seen = new Map();
    const items = [];
    for (const id of await folder.ids()) {
      try {
        const note = await folder.read(id);
        if (!note || note.id !== id) throw new Error("Not a note");
        items.push(note);
        seen.set(id, note);
      } catch {
        await folder.setAside(id).catch(() => {});
        lost.push("a note");
      }
    }
    if (!space && names.has(OLD_NOTES_KEY) && !names.has(`${OLD_NOTES_KEY}~kept`)) {
      let old = null;
      try {
        old = JSON.parse(await readEntry(OLD_NOTES_KEY));
      } catch {
        // Too big to read: it stays, and the server's copies come.
        await kv.setItem(`${OLD_NOTES_KEY}~kept`, "1").catch(() => {});
        lost.push("notes from the last version");
      }
      let moved = old !== null;
      for (const n of Array.isArray(old?.items) ? old.items : []) {
        const id = String(n?.id || "");
        if (!id || seen.has(id)) continue;
        // Sent before, but maybe not in its last form (`unsure`); never sent (`dirty`).
        const kind = ["typed", "ink", "canvas"].includes(n.kind) ? n.kind : "canvas"; // the first ink notes had none
        const note = { ...n, id, kind, _id: n._id ? String(n._id) : null, rev: 1, dirty: !n._id, ...(n._id ? { unsure: true } : {}) };
        items.push(note);
        try {
          await folder.write(id, note);
          seen.set(id, note);
        } catch {
          moved = false; // no room now: the old entry stays until every note has its file
        }
      }
      if (moved) await kv.removeItem(OLD_NOTES_KEY).catch(() => {});
    }
    let gone = [];
    try {
      gone = JSON.parse((await readEntry(`np.notes.gone${space}`)) || "[]");
    } catch {
      // deletions the server never heard of: those notes come back, nothing is lost
    }
    notes = { folder, seen, gone: null };
    store.dispatch(hydrateNotes({ items, gone: Array.isArray(gone) ? gone : [] }));
  }

  async function loadSpace() {
    const lost = [];
    quiet = true;
    try {
      const names = new Set(await kv.getAllKeys().catch(() => []));
      slots = await Promise.all(PARTS.map((part) => loadPart(part, names, lost)));
      await loadNotes(names, lost);
    } finally {
      quiet = false;
    }
    // What was read may be written differently now (an older version's data).
    if (watching) look();
    if (lost.length) tell({ kind: "unreadable", names: [...new Set(lost)] });
  }

  // ---- writing -------------------------------------------------------------

  function look() {
    const state = store.getState();
    let changed = false;
    for (const slot of slots) {
      const refs = slot.part.of(state);
      if (slot.refs && same(slot.refs, refs)) continue;
      slot.refs = refs;
      slot.changed = true;
      changed = true;
    }
    if (notes && (notes.items !== state.notes.items || notes.gone !== state.notes.gone)) changed = true;
    if (changed) soon();
  }

  function soon() {
    const now = Date.now();
    if (!timer) firstChange = now;
    clearTimeout(timer);
    timer = setTimeout(collect, Math.max(0, Math.min(PAUSE_MS, firstChange + LONGEST_MS - now)));
  }

  // Changed parts → the outbox.
  function collect() {
    clearTimeout(timer);
    timer = null;
    const state = store.getState();
    for (const slot of slots) {
      if (!slot.changed) continue;
      slot.changed = false;
      const text = JSON.stringify(slot.part.save(state));
      if (text === slot.text) continue;
      slot.text = text;
      const { place } = slot;
      outbox.set(place, { text, write: () => kv.setItem(place, text) });
    }
    if (notes && state.notes.ready) collectNotes(state.notes);
    return drain();
  }

  function collectNotes({ items, gone }) {
    const { folder, seen } = notes;
    if (notes.items !== items) {
      notes.items = items;
      const left = new Set(seen.keys());
      for (const note of items) {
        left.delete(note.id);
        if (seen.get(note.id) === note) continue;
        seen.set(note.id, note);
        outbox.set(`note ${space} ${note.id}`, { write: () => folder.write(note.id, note) });
      }
      for (const id of left) {
        seen.delete(id);
        outbox.set(`note ${space} ${id}`, { write: () => folder.remove(id) });
      }
    }
    if (notes.gone !== gone) {
      notes.gone = gone;
      const name = `np.notes.gone${space}`;
      const text = JSON.stringify(gone);
      outbox.set(name, { write: () => kv.setItem(name, text) });
    }
  }

  function drain() {
    draining ??= writeAll().then((done) => {
      draining = null;
      if (done && outbox.size) drain(); // came in at the very end
    });
    return draining;
  }

  async function writeAll() {
    clearTimeout(retryTimer);
    let failed = false;
    await null; // the entries of this very tick go together
    while (outbox.size && !failed) {
      for (const [name, entry] of [...outbox]) {
        try {
          await entry.write();
          if (outbox.get(name) === entry) outbox.delete(name);
        } catch {
          failed = true; // it stays in the outbox
        }
      }
    }
    if (failed) {
      retryTimer = setTimeout(drain, RETRY_MS[Math.min(failures, RETRY_MS.length - 1)]);
      failures += 1;
      if (!saidFull) tell({ kind: "full" });
      saidFull = true;
    } else {
      failures = 0;
      saidFull = false;
    }
    return !failed;
  }

  // ---- whose it is ---------------------------------------------------------

  const savePeople = () => kv.setItem(ACCOUNTS_KEY, JSON.stringify(people)).catch(() => {});

  /**
   * This account is here now (before the store hears of the sign-in). Its own
   * things are open when this resolves; anyone else's are put away whole.
   * `homeServer`: a single-user server's built-in user, not an account.
   */
  async function use(account, { homeServer = false } = {}) {
    const id = String(account || "");
    if (!id || id === people.now) {
      if (id && people.main === id && people.homeServer !== homeServer) {
        people.homeServer = homeServer;
        await savePeople();
      }
      return;
    }
    const joins = people.main === null || (people.homeServer && !homeServer && people.now === people.main);
    const moved = joins && people.main !== null;
    if (joins) people = { main: id, now: id, homeServer };
    else people = { ...people, now: id };
    const next = id === people.main ? "" : `@${id}`;
    if (next !== space) {
      await collect();
      collect(); // and what changed while that was being written
      watching = false;
      space = next;
      store.dispatch(startOver());
      store.dispatch(refreshDay());
      watching = true;
      await loadSpace();
      store.dispatch(allHere());
    } else if (moved) {
      // The same person on a server with accounts: the day and the notes are
      // new there and start from the beginning.
      store.dispatch(joinDay(id));
      store.dispatch(notesMoveOn());
    }
    await savePeople();
  }

  /**
   * The account that is here was deleted: nothing of it stays on this phone. Until
   * the next sign-in nothing is kept; `allHere` is the caller's, once nobody is
   * signed in any more.
   */
  async function forget() {
    watching = false;
    clearTimeout(timer);
    clearTimeout(retryTimer);
    timer = null;
    outbox.clear();
    await draining; // what is being written right now lands first
    outbox.clear();
    slots = [];
    notes = null;
    store.dispatch(startOver());
    // Written down first: a killed app or a busy disk leaves the rest for the next
    // start. Its plain names stay nobody's: the next account must not take them
    // for its own.
    people = { main: people.now === people.main ? "deleted" : people.main, now: null, homeServer: false, wipe: [...(people.wipe || []), space] };
    space = null;
    await savePeople();
    await wipe();
  }

  async function wipe() {
    for (const gone of people.wipe || []) {
      try {
        const bases = [...PARTS.map((part) => part.key), OLD_NOTES_KEY, "np.notes.gone"].map((key) => key + gone);
        const names = await kv.getAllKeys();
        await kv.multiRemove(names.filter((name) => bases.some((base) => name === base || name.startsWith(`${base}~`))));
        for (const folder of FOLDERS) await files(folder + gone).clear();
        people = { ...people, wipe: people.wipe.filter((x) => x !== gone) };
        await savePeople();
      } catch {
        // at the next start
      }
    }
  }

  /** Reads everything; `signedIn` = a session from a server with accounts is stored. */
  async function load({ signedIn = false } = {}) {
    try {
      const saved = JSON.parse((await readEntry(ACCOUNTS_KEY)) || "null");
      if (saved) people = { ...people, ...saved };
    } catch {
      // Without it everything here is the main account's, as before accounts were kept apart.
    }
    await wipe();
    if (people.main && !people.now) {
      space = null; // the last one here deleted their account
      return;
    }
    space = people.now && people.now !== people.main ? `@${people.now}` : "";
    await loadSpace();
    if (!people.main) {
      // Before version 5 only the day knew whose it was. With no session stored
      // that was a home server without accounts.
      const owner = store.getState().home.sync.owner;
      if (owner) {
        people = { main: owner, now: owner, homeServer: !signedIn };
        await savePeople();
      }
    }
    watching = true;
    look();
  }

  const unsubscribe = store.subscribe(() => {
    if (watching && !quiet) look();
  });

  return {
    load,
    use,
    forget,
    /** Everything changed so far, now (the app is going to the background). */
    flush: collect,
    who: () => people.now,
    /** What this account's own names end in: "" | "@id" | null (nobody is here). */
    space: () => space,
    stop() {
      unsubscribe();
      clearTimeout(timer);
      clearTimeout(retryTimer);
    },
  };
}
