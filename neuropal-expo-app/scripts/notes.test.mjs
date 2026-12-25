// Notes between the phone and the server (store/slices/notesSlice.js,
// services/notesSync.js): the real store, sync loop and HTTP layer against a
// small server that behaves like neuropal-backend/src/routes/notes.js.
import assert from "node:assert/strict";
import { mock, test } from "node:test";

import { configureStore } from "@reduxjs/toolkit";

import { connectServer, server, settle } from "./stubs.mjs";

const link = await import("../src/store/ApiLink.js");
const net = await import("../src/services/network.js");
await connectServer(net.apiClient);
const { rootReducer } = await import("../src/store/reducer.js");
const N = await import("../src/store/slices/notesSlice.js");
const A = await import("../src/store/slices/authSlice.js");
const { AppState } = await import("react-native");
await link.apiReady;
await settle();

const pen = (n) => ({ points: [[n, n], [n + 1, n + 1]], color: "#000000", width: 2 });
const strokes = (...ns) => ns.map(pen);
const later = () => {
  let done;
  const promise = new Promise((r) => (done = r));
  return { promise, done };
};

// The server's notes: id → document. `gate(request)` can hold a request back or
// answer for it; `lose` drops an answer after the work is done.
function notesServer() {
  const db = new Map();
  let clock = Date.parse("2026-12-20T10:00:00.000Z");
  const stamp = () => new Date((clock += 1000)).toISOString();
  const s = { db, gate: null, lose: null, posts: 0, puts: 0 };
  s.put = (id, fields) => db.set(id, { _id: id, kind: "canvas", title: "Note", strokes: [], blocks: [], createdAt: stamp(), updatedAt: stamp(), ...fields });
  server.requests.length = 0;
  server.handler = async (r) => {
    const held = await s.gate?.(r);
    if (held) return held;
    const id = r.url.split("/")[1];
    let answer;
    if (r.method === "GET") answer = { data: structuredClone([...db.values()]) };
    else if (r.method === "POST") {
      const before = [...db.values()].find((n) => n.clientId && n.clientId === r.body.clientId);
      if (!before) s.posts += 1;
      const made = before?._id || `srv${s.posts}`;
      s.put(made, r.body);
      answer = { data: structuredClone(db.get(made)) };
    } else if (!db.has(id)) answer = { status: 404, data: { error: "note not found" } };
    else if (r.method === "DELETE") {
      db.delete(id);
      answer = { data: { ok: true } };
    } else if (r.body.base && db.get(id).updatedAt > r.body.base) {
      answer = { status: 409, data: { error: "this note was changed on another device", note: structuredClone(db.get(id)) } };
    } else {
      s.puts += 1;
      const { base: _base, ...fields } = r.body;
      db.set(id, { ...db.get(id), ...fields, updatedAt: stamp() });
      answer = { data: structuredClone(db.get(id)) };
    }
    return s.lose?.(r) ? "offline" : answer;
  };
  return s;
}

const mine = (store) => store.getState().notes.items;
let runs = 0;
// A start of the app: `saved` = what the phone's files held.
async function withApp(saved, fn, { user = "u1" } = {}) {
  mock.timers.enable({ apis: ["setTimeout"] });
  const store = configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
  store.dispatch(N.hydrateNotes(structuredClone(saved)));
  store.dispatch(A.hydrateUser({ id: user }));
  const sync = await import(`../src/services/notesSync.js?run=${(runs += 1)}`);
  const stop = sync.startNotesSync(store);
  const pass = async (ms) => {
    for (let t = 0; t < ms; t += 500) {
      mock.timers.tick(500);
      await settle(3);
    }
  };
  await settle();
  try {
    await fn({ store, sync, pass, notes: () => mine(store) });
  } finally {
    stop();
    mock.timers.reset();
  }
  return { items: structuredClone(mine(store)), gone: structuredClone(store.getState().notes.gone) };
}
const NOTHING = { items: [], gone: [] };

test("an edit that didn't reach the server survives the list and a restart, and is sent later", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1) });
  const saved = await withApp(NOTHING, async ({ store, pass }) => {
    s.gate = async (r) => (r.method === "GET" ? null : "offline");
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2, 3) }));
    await pass(3000);
    assert.equal(mine(store)[0].dirty, true);
  });
  // the next day, still no luck with saving: the list comes, the edit stays
  const again = await withApp(saved, async ({ sync, notes }) => {
    await sync.refreshNotes();
    assert.equal(notes()[0].strokes.length, 3);
  });
  s.gate = null;
  await withApp(again, async ({ notes, pass }) => {
    await pass(6000);
    assert.equal(notes()[0].dirty, false);
  });
  assert.equal(s.db.get("s1").strokes.length, 3);
});

test("back out of a note: a list older than the save changes nothing, and the next edit loses nothing", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, sync, notes, pass }) => {
    const save = later();
    s.gate = async (r) => {
      if (r.method === "PUT") await save.promise;
      return null;
    };
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2, 3, 4) }));
    sync.flushNotes();
    await sync.refreshNotes(); // answers first, with the old version
    assert.equal(notes()[0].strokes.length, 4);
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2, 3, 4, 5) }));
    save.done();
    await pass(3000);
    assert.equal(notes()[0].strokes.length, 5);
    assert.equal(notes()[0].dirty, false);
  });
  assert.equal(s.db.get("s1").strokes.length, 5);
});

test("a list asked for before a save is confirmed, but answered after it, is the older one", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, sync, notes }) => {
    const list = later();
    const old = structuredClone([...s.db.values()]);
    s.gate = async (r) => {
      if (r.method !== "GET") return null;
      await list.promise;
      return { data: old };
    };
    const reading = sync.refreshNotes();
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2) }));
    await sync.flushNotes();
    assert.equal(notes()[0].dirty, false);
    list.done();
    await reading;
    assert.equal(notes()[0].strokes.length, 2);
  });
});

test("one save per note at a time, the newest content last", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, sync, pass }) => {
    let out = 0;
    let most = 0;
    const slow = later();
    s.gate = async (r) => {
      if (r.method !== "PUT") return null;
      out += 1;
      most = Math.max(most, out);
      if (r.body.strokes.length === 2) await slow.promise; // the first is the slowest
      out -= 1;
      return null;
    };
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2) }));
    sync.flushNotes();
    await settle();
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2, 3) }));
    sync.flushNotes();
    await settle();
    slow.done();
    await pass(1000);
    assert.equal(most, 1);
  });
  assert.equal(s.db.get("s1").strokes.length, 3);
});

test("notes are made without a connection, and exist once even when an answer got lost", async () => {
  const s = notesServer();
  const saved = await withApp(NOTHING, async ({ store, notes, pass }) => {
    s.gate = async () => "offline";
    store.dispatch(N.addNote({ title: "On the train" }));
    store.dispatch(N.saveNote({ id: notes()[0].id, strokes: strokes(1) }));
    await pass(2000);
    s.gate = null;
    s.lose = (r) => r.method === "POST"; // it arrives, the answer doesn't
    await pass(40000);
    assert.equal(s.db.size, 1);
    s.lose = null;
  });
  await withApp(saved, async ({ store, notes, pass }) => {
    await pass(6000);
    assert.equal(notes().length, 1);
    assert.equal(notes()[0].dirty, false);
    store.dispatch(N.saveNote({ id: notes()[0].id, strokes: strokes(1, 2) }));
    await pass(2000);
  });
  assert.equal(s.db.size, 1);
  assert.equal([...s.db.values()][0].strokes.length, 2);
});

test("a note version 4 never sent is sent once, however often Notes opens", async () => {
  const s = notesServer();
  let saved = { items: [{ id: "n-old", _id: null, kind: "ink", title: "Old ink", strokes: strokes(1), dirty: true, rev: 1, updatedAt: "2026-11-01T10:00:00.000Z" }], gone: [] };
  for (let i = 0; i < 4; i += 1) saved = await withApp(saved, async ({ sync, pass }) => sync.refreshNotes().then(() => pass(2000)));
  assert.equal(s.db.size, 1);
  assert.equal(saved.items.length, 1);
});

test("version 4 kept no record of failed saves: a later edit here wins, otherwise the server's copy does", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1), updatedAt: "2026-12-01T10:00:00.000Z" });
  s.put("s2", { strokes: strokes(7, 8), updatedAt: "2026-12-03T10:00:00.000Z" });
  const old = (id, extra) => ({ id, _id: id, kind: "canvas", title: "Note", blocks: [], unsure: true, dirty: false, rev: 1, ...extra });
  await withApp(
    {
      items: [
        old("s1", { strokes: strokes(1, 2, 3), updatedAt: "2026-12-02T10:00:00.000Z" }), // the save failed
        old("s2", { strokes: strokes(7), updatedAt: "2026-12-02T10:00:00.000Z" }), // edited elsewhere since
      ],
      gone: [],
    },
    async ({ pass }) => pass(3000)
  );
  assert.equal(s.db.get("s1").strokes.length, 3);
  assert.equal(s.db.get("s2").strokes.length, 2);
});

test("edited here and on another device: both versions stay", async () => {
  const s = notesServer();
  s.put("s1", { title: "Plan", strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, sync, notes, pass }) => {
    s.gate = async (r) => (r.method === "GET" ? null : "offline");
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2) }));
    await pass(2000);
    s.db.set("s1", { ...s.db.get("s1"), strokes: strokes(1, 9, 9), updatedAt: "2026-12-24T10:00:00.000Z" });
    await sync.refreshNotes();
    assert.deepEqual(Object.fromEntries(notes().map((n) => [n.title, n.strokes.length])), { Plan: 2, "Plan (from another device)": 3 });
    s.gate = null;
    await pass(40000);
    await sync.refreshNotes();
    assert.equal(notes().length, 2, "and no third one appears");
  });
  assert.deepEqual([...s.db.values()].map((n) => n.strokes.length).sort(), [2, 3]);
});

test("written on another device while the note was open here: the next stroke takes nothing away", async () => {
  const s = notesServer();
  s.put("s1", { title: "Plan", strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, notes, pass }) => {
    await pass(2000);
    s.put("s1", { ...s.db.get("s1"), strokes: strokes(1, 7, 8, 9), updatedAt: "2026-12-24T10:00:00.000Z" });
    store.dispatch(N.saveNote({ id: "s1", strokes: strokes(1, 2) }));
    await pass(8000);
    assert.deepEqual(Object.fromEntries(notes().map((n) => [n.title, n.strokes.length])), { Plan: 2, "Plan (from another device)": 4 });
    assert.ok(notes().every((n) => !n.dirty), "and both are sent");
  });
  assert.deepEqual([...s.db.values()].map((n) => n.strokes.length).sort(), [2, 4]);
});

test("the app is closed before the answer to a first save is written down: still one note", async () => {
  const s = notesServer();
  let onDisk = null;
  await withApp(NOTHING, async ({ store, notes, pass }) => {
    store.dispatch(N.addNote({ title: "Quick thought", strokes: strokes(1) }));
    onDisk = structuredClone(notes()); // the last thing the phone wrote
    await pass(3000);
    assert.equal(s.db.size, 1);
  });
  await withApp({ items: onDisk, gone: [] }, async ({ store, notes, pass }) => {
    await pass(3000);
    assert.equal(notes().length, 1);
    assert.equal(notes()[0].dirty, false);
    store.dispatch(N.saveNote({ id: notes()[0].id, strokes: strokes(1, 2) }));
    await pass(3000);
  });
  assert.deepEqual([...s.db.values()].map((n) => n.strokes.length), [2]);
});

test("notes of version 4 from another server stay, and go to this one as new ones", async () => {
  const s = notesServer();
  s.put("s1", { title: "Known here", strokes: strokes(1), updatedAt: "2026-12-01T10:00:00.000Z" });
  const old = (id, title) => ({ id, _id: id, kind: "canvas", title, blocks: [], strokes: strokes(1), unsure: true, dirty: false, rev: 1, updatedAt: "2026-12-01T10:00:00.000Z" });
  const { items } = await withApp({ items: [old("s1", "Known here"), old("h1", "From the home server")], gone: [] }, async ({ pass }) => pass(4000));
  assert.deepEqual(items.map((n) => n.title).sort(), ["From the home server", "Known here"]);
  assert.deepEqual([...s.db.values()].map((n) => n.title).sort(), ["From the home server", "Known here"]);
  assert.ok(items.every((n) => n._id && !n.dirty && !n.unsure));
});

test("deleted on another device: gone here too, unless it was edited here since", async () => {
  const s = notesServer();
  s.put("s1", {});
  s.put("s2", { strokes: strokes(1) });
  await withApp(NOTHING, async ({ store, sync, notes, pass }) => {
    s.gate = async (r) => (r.method === "PUT" ? "offline" : null);
    store.dispatch(N.saveNote({ id: "s2", strokes: strokes(1, 2) }));
    await pass(2000);
    s.db.clear();
    s.gate = null;
    await sync.refreshNotes();
    assert.deepEqual(notes().map((n) => n.strokes.length), [2]);
    await pass(40000);
    assert.equal(notes()[0].dirty, false);
  });
  assert.equal(s.db.size, 1);
});

test("deleting waits for Undo; leaving the app doesn't", async () => {
  const s = notesServer();
  s.put("s1", { strokes: strokes(1) });
  s.put("s2", {});
  await withApp(NOTHING, async ({ store, notes, pass }) => {
    const note = notes().find((n) => n.id === "s1");
    store.dispatch(N.removeNote("s1"));
    await pass(4000);
    store.dispatch(N.restoreNote(note));
    await pass(10000);
    assert.ok(s.db.has("s1"), "undone in time: nothing was sent");
    assert.equal(notes().length, 2);

    store.dispatch(N.removeNote("s1"));
    await pass(8000);
    assert.equal(s.db.has("s1"), false);
    store.dispatch(N.restoreNote(note)); // later than the offer, from anywhere
    await pass(3000);
    assert.equal([...s.db.values()].filter((n) => n.strokes.length === 1).length, 1);

    store.dispatch(N.removeNote("s2"));
    AppState.emit("background");
    await settle();
    assert.equal(s.db.has("s2"), false);
    AppState.emit("active");
  });
});

test("a note the server won't take stays here and is tried again only after an edit", async () => {
  const s = notesServer();
  s.gate = async (r) => (r.method === "POST" && r.body.strokes.length > 2 ? { status: 413, data: { error: "too large" } } : null);
  await withApp(NOTHING, async ({ store, notes, pass }) => {
    store.dispatch(N.addNote({ title: "Big", strokes: strokes(1, 2, 3) }));
    await pass(60000);
    assert.equal(notes()[0].problem, "too-big");
    assert.equal(server.requests.filter((r) => r.method === "POST").length, 1);
    store.dispatch(N.saveNote({ id: notes()[0].id, strokes: strokes(1) }));
    await pass(2000);
    assert.equal(notes()[0].dirty, false);
  });
});

test("leaving the app sends at once", async () => {
  const s = notesServer();
  await withApp(NOTHING, async ({ store }) => {
    store.dispatch(N.addNote({ title: "Quick" }));
    AppState.emit("background");
    await settle();
    assert.equal(s.db.size, 1);
    AppState.emit("active");
  });
});

test("an answer for someone who has left the phone meanwhile is dropped", async () => {
  const s = notesServer();
  await withApp(NOTHING, async ({ store, sync, notes }) => {
    const slow = later();
    s.gate = async (r) => {
      if (r.method === "POST") await slow.promise;
      return null;
    };
    store.dispatch(N.addNote({ title: "A's" }));
    sync.flushNotes();
    await settle();
    store.dispatch({ type: "person/startOver" });
    store.dispatch(N.hydrateNotes(NOTHING));
    store.dispatch(A.hydrateUser({ id: "u2" }));
    s.gate = async (r) => (r.method === "GET" ? { data: [] } : null);
    slow.done();
    await settle();
    assert.deepEqual(notes(), []);
    assert.deepEqual(store.getState().notes.gone, []);
  });
});
