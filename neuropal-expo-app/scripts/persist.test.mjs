// What the phone keeps (src/store/persist.js), with the app's real store and
// slices: a store as version 4 wrote it, entries that can't be read, a full
// disk, and another person signing in.
import assert from "node:assert/strict";
import { beforeEach, test } from "node:test";

import { configureStore } from "@reduxjs/toolkit";

import { AsyncStorage, disk, diskFaults, kv, kvFaults, kvLog, settle } from "./stubs.mjs";

const { createPersistence } = await import("../src/store/persist.js");
const { rootReducer } = await import("../src/store/reducer.js");
const { fileStore } = await import("../src/services/fileStore.js");
const H = await import("../src/store/slices/homeSlice.js");
const P = await import("../src/store/slices/palSlice.js");
const N = await import("../src/store/slices/notesSlice.js");
const L = await import("../src/store/slices/lookSlice.js");
const R = await import("../src/store/slices/readerSlice.js");
const REM = await import("../src/store/slices/remindersSlice.js");
const A = await import("../src/store/slices/authSlice.js");

const wait = (ms) => new Promise((r) => setTimeout(r, ms));

beforeEach(() => {
  kv.clear();
  disk.clear();
  kvLog.length = 0;
  Object.assign(kvFaults, { get: null, set: null });
  Object.assign(diskFaults, { write: null, move: null });
});

// One start of the app on this phone.
async function start(options) {
  const store = configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
  const told = [];
  const phone = createPersistence({ store, kv: AsyncStorage, files: fileStore, tell: (t) => told.push(t) });
  await phone.load(options);
  return { store, phone, told, state: () => store.getState(), stop: () => phone.stop() };
}

const stroke = (n) => ({ points: Array.from({ length: 12 }, (_, i) => [n + i, 2 * i]), color: "#112233", width: 4 });
const serverNote = (id, extra = {}) => ({
  _id: id,
  id,
  userId: "u-home",
  kind: "canvas",
  title: `Note ${id}`,
  strokes: [stroke(1), stroke(2)],
  blocks: [{ id: "b-1", type: "text", x: 8, y: 8, w: -1, content: "ψ" }],
  contentMarkdown: "",
  createdAt: "2026-12-01T10:00:00.000Z",
  updatedAt: "2026-12-02T10:00:00.000Z",
  ...extra,
});

// The eleven entries exactly as version 0.4.0 wrote them (AppProviders.getPersistedSlices).
function writeVersion4() {
  const day = {
    nervousState: "yellow",
    nervousLevel: 0.5,
    checkins: [{ state: "yellow", level: 0.5, at: "2026-12-20T09:00:00.000Z" }],
    tasks: [{ id: "t-1", title: "Read one page", done: false, createdAt: "2026-12-01T08:00:00.000Z", updatedAt: "2026-12-01T08:00:00.000Z", doneOn: null, tickAt: null }],
    anchors: [{ id: "a-1", title: "Morning meds", subtitle: "Blue, with water", time: { hour: 8, minute: 15 }, status: "upcoming", icon: "medication", createdAt: "2026-12-01T08:00:00.000Z", updatedAt: "2026-12-01T08:00:00.000Z", doneOn: null, tickAt: null }],
    todos: [{ id: "td-1", title: "Order the SPAD cable", done: false, createdAt: "2026-12-01T08:00:00.000Z", updatedAt: "2026-12-01T08:00:00.000Z" }],
    dayStamp: "2026-12-20",
    sync: { enabled: true, gen: 3, owner: "u-home", gone: { tasks: [], anchors: [], todos: [] }, lastSyncAt: "2026-12-20T09:00:01.000Z" },
  };
  const big = { toc: [{ title: "1" }], pageMap: [[1, 0]], epub: { spine: [{ href: "a.xhtml" }], toc: [] } };
  const entries = {
    "np.ui.v3": { theme: "sepia", accent: "green", readerFont: "atkinson", readerLayout: "split", density: "calm", fontSize: 24, lineSpacing: 1.9, wpm: 260, voice: "soft", voiceId: "it-it-x", speakEquations: "off", reduceMotion: true },
    "np.look.v1": { skin: "signal", signal: { base: "Bone" }, suggestLooks: true, pal: { name: "Bo" }, home: { tiles: [], rules: [] }, updatedAt: "2026-12-10T10:00:00.000Z", introSeen: true },
    "np.onboarding.v3": { conditions: ["adhd"], energyPattern: "morning", primaryUse: "research", completed: true },
    "np.home.v2": day,
    "np.library.v2": { docs: [{ _id: "d1", id: "d1", title: "Squeezed light", status: "ready", readingProgress: 0.4, ...big }] },
    "np.reader.v2": { messages: [{ id: "c-1", paragraphId: "doc-d1-s-0-3", question: "Why?", answer: "Because.", citations: ["p. 2"], at: "2026-12-10T10:00:00.000Z" }] },
    "np.focus.v1": { running: false, phase: "work", endsAt: null, workMin: 40, breakMin: 5, cyclesDone: 2, notificationId: null },
    "np.reminders.v1": { items: [{ id: "r-1", title: "Evening meds", at: 1798000000000, notificationId: "x", category: "medication", done: false }] },
    "np.flashcards.v1": { byDoc: { d1: { cards: [{ front: "a", back: "b" }], generatedAt: "2026-12-10T10:00:00.000Z" } } },
    "np.notes.v1": { items: [serverNote("s1"), { id: "n-old", title: "Never sent", kind: "ink", strokes: [stroke(5)], updatedAt: "2026-11-01T10:00:00.000Z" }] },
    "np.pal.v1": { bubbleHidden: true, dump: [{ id: "x1", text: "Ask about the beam splitter", at: "2026-12-10T10:00:00.000Z" }], dumpGone: [], chat: [{ id: "m1", role: "user", text: "hi", at: "2026-12-10T10:00:00.000Z" }], sit: null, sits: [] },
  };
  for (const [key, value] of Object.entries(entries)) kv.set(key, JSON.stringify(value));
  return entries;
}

function assertVersion4(s) {
  assert.equal(s.ui.theme, "sepia");
  assert.equal(s.ui.voiceId, "it-it-x");
  assert.equal(s.ui.reduceMotion, true);
  assert.equal(s.look.skin, "signal");
  assert.equal(s.look.pal.name, "Bo");
  assert.equal(s.onboarding.completed, true);
  assert.deepEqual(s.home.todos.map((t) => t.title), ["Order the SPAD cable"]);
  assert.deepEqual(s.home.checkins, [{ state: "yellow", level: 0.5, at: "2026-12-20T09:00:00.000Z" }]);
  assert.equal(s.home.sync.gen, 3);
  assert.deepEqual(s.library.docs.map((d) => [d.title, d.readingProgress]), [["Squeezed light", 0.4]]);
  assert.equal(s.reader.messages[0].answer, "Because.");
  assert.deepEqual([s.reader.settings.font, s.reader.settings.size, s.reader.settings.lineHeight], ["atkinson", 24, 1.9]);
  assert.equal(s.focus.workMin, 40);
  assert.equal(s.reminders.items[0].title, "Evening meds");
  assert.equal(s.flashcards.byDoc.d1.cards.length, 1);
  assert.equal(s.pal.dump[0].text, "Ask about the beam splitter");
  assert.equal(s.pal.chat.length, 1);
  assert.deepEqual(new Set(s.notes.items.map((n) => n.title)), new Set(["Note s1", "Never sent"]));
  assert.equal(s.notes.items.find((n) => n.id === "s1").strokes.length, 2);
}

test("a store as version 4 wrote it comes over whole, and is smaller afterwards", async () => {
  writeVersion4();
  const one = await start();
  assertVersion4(one.state());
  assert.deepEqual(one.told, []);
  await one.phone.flush();
  one.stop();

  // notes are files now, one each; the old entry is gone
  assert.equal(kv.has("np.notes.v1"), false);
  assert.deepEqual([...disk.keys()].sort(), ["file:///data/files/np/notes/n-old.json", "file:///data/files/np/notes/s1.json"]);
  // the library without the reader's business
  const saved = JSON.parse(kv.get("np.library.v2")).docs[0];
  assert.equal(saved.title, "Squeezed light");
  for (const field of ["toc", "pageMap", "epub"]) assert.equal(field in saved, false, field);

  const two = await start();
  assertVersion4(two.state());
  two.stop();
  // what version 4 never sent still has to go; what it sent may not have arrived
  const byId = Object.fromEntries(two.state().notes.items.map((n) => [n.id, n]));
  assert.equal(byId["n-old"].dirty, true);
  assert.equal(byId.s1.unsure, true);
});

for (const [what, breakIt] of [
  ["damaged", () => kv.set("np.look.v1", '{"skin":"signal","sig')],
  ["too big for Android", () => (kvFaults.get = (key) => key === "np.look.v1")],
]) {
  test(`one ${what} entry costs nothing else, is never written over, and is mentioned once`, async () => {
    writeVersion4();
    breakIt();
    const raw = kv.get("np.look.v1");

    const one = await start();
    assert.equal(one.state().look.skin, "classic");
    assert.deepEqual(one.state().home.todos.map((t) => t.title), ["Order the SPAD cable"]);
    assert.equal(one.state().onboarding.completed, true);
    assert.equal(one.state().reminders.items.length, 1);
    assert.deepEqual(one.told, [{ kind: "unreadable", names: ["the look of the app"] }]);
    one.store.dispatch(L.setSkin("signal"));
    await one.phone.flush();
    one.stop();
    assert.equal(kv.get("np.look.v1"), raw, "the old entry is as it was");

    const two = await start();
    assert.deepEqual(two.told, [], "said once");
    assert.equal(two.state().look.skin, "signal", "what was set since is kept");
    two.stop();
    assert.equal(kv.get("np.look.v1"), raw);
  });
}

test("a disk that is busy for a moment hides nothing", async () => {
  writeVersion4();
  let failures = 2;
  kvFaults.get = (key) => key === "np.home.v2" && failures-- > 0;
  const real = AsyncStorage.getItem;
  AsyncStorage.getItem = async (key) => {
    if (kvFaults.get(key)) throw new Error("database is locked");
    return kv.get(key) ?? null;
  };
  try {
    const app = await start();
    assertVersion4(app.state());
    assert.deepEqual(app.told, []);
    app.stop();
  } finally {
    AsyncStorage.getItem = real;
  }
});

test("notes too big to read back: everything else is there, the entry stays, new notes work", async () => {
  writeVersion4();
  kvFaults.get = (key) => key === "np.notes.v1";
  const raw = kv.get("np.notes.v1");
  const one = await start();
  assert.deepEqual(one.state().home.todos.length, 1);
  assert.deepEqual(one.told, [{ kind: "unreadable", names: ["notes from the last version"] }]);
  one.store.dispatch(N.addNote({ title: "After" }));
  await one.phone.flush();
  one.stop();
  assert.equal(kv.get("np.notes.v1"), raw);
  const two = await start();
  assert.deepEqual(two.told, []);
  assert.deepEqual(two.state().notes.items.map((n) => n.title), ["After"]);
  two.stop();
});

test("only what changed is written, after a pause; reading aloud writes nothing", async () => {
  const app = await start();
  await app.phone.flush();
  kvLog.length = 0;
  for (let i = 0; i < 50; i += 1) app.store.dispatch(R.setReader({ docId: "d1", playing: i % 2 === 0 }));
  await wait(900);
  assert.deepEqual(kvLog, []);

  app.store.dispatch(H.addTodo("one"));
  app.store.dispatch(H.addTodo("two"));
  await settle();
  assert.deepEqual(kvLog, [], "not at once");
  await wait(900);
  assert.deepEqual(kvLog, [["set", "np.home.v2"]], "once, and only the day");
  app.stop();
});

test("changes that keep coming are still written every few seconds", async (t) => {
  const app = await start();
  await app.phone.flush();
  t.mock.timers.enable({ apis: ["setTimeout", "Date"] });
  kvLog.length = 0;
  for (let i = 0; i < 25; i += 1) {
    app.store.dispatch(H.addTodo(`item ${i}`));
    t.mock.timers.tick(200);
    await settle(1);
  }
  const during = kvLog.length;
  t.mock.timers.reset();
  assert.ok(during >= 1, "five seconds of typing without a save");
  app.stop();
});

test("a full disk: said once, kept, and written when there is room", async (t) => {
  const app = await start();
  await app.phone.flush();
  t.mock.timers.enable({ apis: ["setTimeout"] });
  kvFaults.set = () => true;
  app.store.dispatch(H.addTodo("must not be lost"));
  await app.phone.flush();
  app.store.dispatch(H.addTodo("nor this"));
  await app.phone.flush();
  assert.deepEqual(app.told, [{ kind: "full" }]);
  assert.equal(String(kv.get("np.home.v2")).includes("must not be lost"), false);
  kvFaults.set = null;
  t.mock.timers.tick(31000);
  await settle();
  const saved = JSON.parse(kv.get("np.home.v2")).todos.map((x) => x.title);
  assert.deepEqual(saved, ["must not be lost", "nor this"]);
  app.stop();
});

test("notes: one file each, only the edited one is written, a killed app leaves the old one whole", async () => {
  const one = await start();
  one.store.dispatch(N.addNote({ title: "A", strokes: [stroke(1)] }));
  one.store.dispatch(N.addNote({ title: "B", strokes: [stroke(2)] }));
  await one.phone.flush();
  const [b, a] = one.state().notes.items;
  const path = (n) => `file:///data/files/np/notes/${n.id}.json`;
  const fileB = disk.get(path(b));

  const writes = [];
  diskFaults.write = (p) => void writes.push(p);
  one.store.dispatch(N.saveNote({ id: a.id, strokes: [stroke(1), stroke(3)] }));
  await one.phone.flush();
  assert.deepEqual(writes, [`${path(a)}.new`]);
  assert.equal(disk.get(path(b)), fileB);

  const whole = disk.get(path(a));
  diskFaults.write = () => true;
  one.store.dispatch(N.saveNote({ id: a.id, strokes: [stroke(9)] }));
  await one.phone.flush();
  assert.equal(disk.get(path(a)), whole, "the half-written copy never takes the note's name");
  one.stop();
  diskFaults.write = null;

  const two = await start();
  assert.equal(two.state().notes.items.find((n) => n.id === a.id).strokes.length, 2);
  two.store.dispatch(N.removeNote(a.id));
  await two.phone.flush();
  assert.equal(disk.has(path(a)), false);
  two.stop();
});

test("a damaged note file is kept aside; the other notes open", async () => {
  const one = await start();
  one.store.dispatch(N.addNote({ title: "good" }));
  await one.phone.flush();
  one.stop();
  disk.set("file:///data/files/np/notes/n-bad.json", '{"id":"n-bad","stro');
  const two = await start();
  assert.deepEqual(two.state().notes.items.map((n) => n.title), ["good"]);
  assert.deepEqual(two.told, [{ kind: "unreadable", names: ["a note"] }]);
  assert.equal(disk.get("file:///data/files/np/notes/n-bad.json.unreadable"), '{"id":"n-bad","stro');
  two.stop();
});

// ---- whose things these are ----------------------------------------------------

const signIn = async (app, id) => {
  await app.phone.use(id);
  app.store.dispatch(A.hydrateUser({ id }));
};

test("another account finds nothing of the first; the first one's things come back whole", async () => {
  const app = await start();
  await signIn(app, "u-a");
  app.store.dispatch(H.addTodo("A, never synced"));
  app.store.dispatch(P.addDump("A's thought"));
  app.store.dispatch(P.pushChat({ role: "user", text: "A's chat" }));
  app.store.dispatch(REM.addReminder({ id: "r-a", title: "Lamotrigine", at: Date.now() + 1e6, done: false }));
  app.store.dispatch(N.addNote({ title: "A's note" }));
  app.store.dispatch(L.setSkin("signal"));

  await signIn(app, "u-b");
  const b = app.state();
  assert.deepEqual([b.home.todos, b.pal.dump, b.pal.chat, b.reminders.items, b.notes.items], [[], [], [], [], []]);
  assert.equal(b.look.skin, "classic");
  assert.equal(b.look.updatedAt, null, "B's own look comes from the server, A's never goes there");
  assert.equal(b.home.sync.owner, null);
  app.store.dispatch(H.addTodo("B's"));
  await app.phone.flush();
  app.stop();

  // the app is started again while B is signed in
  const next = await start({ signedIn: true });
  assert.deepEqual(next.state().home.todos.map((t) => t.title), ["B's"]);
  await signIn(next, "u-a");
  const a = next.state();
  assert.deepEqual(a.home.todos.map((t) => t.title), ["A, never synced"]);
  assert.equal(a.pal.dump[0].text, "A's thought");
  assert.equal(a.pal.chat[0].text, "A's chat");
  assert.equal(a.reminders.items[0].title, "Lamotrigine");
  assert.deepEqual(a.notes.items.map((n) => n.title), ["A's note"]);
  assert.equal(a.look.skin, "signal");
  next.stop();
});

test("what was made without an account joins the first one", async () => {
  const app = await start();
  app.store.dispatch(H.addTodo("before signing in"));
  await signIn(app, "u-a");
  assert.deepEqual(app.state().home.todos.map((t) => t.title), ["before signing in"]);
  app.stop();
});

test("moving from a home server without accounts to one with accounts takes everything along", async () => {
  writeVersion4(); // its day belongs to the home server's built-in user
  const app = await start({ signedIn: false });
  await signIn(app, "u-cloud");
  const s = app.state();
  assertVersion4({ ...s, home: { ...s.home, sync: { ...s.home.sync, gen: 3 } } });
  assert.equal(s.home.sync.owner, "u-cloud");
  assert.equal(s.home.sync.gen, 0);
  assert.ok(s.notes.items.every((n) => n._id === null && n.dirty), "every note is new on that server");
  app.stop();
});

test("version 4 with an account: signing in as someone else keeps its day apart", async () => {
  writeVersion4();
  const app = await start({ signedIn: true });
  await signIn(app, "u-other");
  assert.deepEqual(app.state().home.todos, []);
  await signIn(app, "u-home");
  assertVersion4(app.state());
  app.stop();
});
