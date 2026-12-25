// Sessions and accounts (src/store/ApiLink.js, services/session.js,
// services/appearanceSync.js) with the real store, storage and HTTP layer.
import assert from "node:assert/strict";
import { test } from "node:test";

import { AsyncStorage, connectServer, disk, kv, secure, server, settle } from "./stubs.mjs";

process.env.EXPO_PUBLIC_API_BASE_URL = "http://home.test";
process.env.EXPO_PUBLIC_API_FALLBACK_URLS = "http://cloud.test";

const link = await import("../src/store/ApiLink.js");
const net = await import("../src/services/network.js");
await connectServer(net.apiClient);
const { configureStore } = await import("@reduxjs/toolkit");
const { rootReducer } = await import("../src/store/reducer.js");
const { createPersistence } = await import("../src/store/persist.js");
const { fileStore } = await import("../src/services/fileStore.js");
const session = await import("../src/services/session.js");
const { startAppearanceSync } = await import("../src/services/appearanceSync.js");
const H = await import("../src/store/slices/homeSlice.js");
const L = await import("../src/store/slices/lookSlice.js");
const N = await import("../src/store/slices/notesSlice.js");

await link.apiReady;
await settle();

const later = () => {
  let done;
  const promise = new Promise((r) => (done = r));
  return { promise, done };
};
const only = (host) => async (url) => ({ ok: url.startsWith(host), status: url.startsWith(host) ? 200 : 503 });

test("a session goes only to the server it came from, whatever address the app has moved to", async () => {
  await link.saveSession({ host: "http://home.test", token: "home-token", userId: "u1" });
  server.handler = async () => ({ data: [] });
  server.requests.length = 0;
  await net.apiClient.get("documents");
  assert.equal(server.requests.at(-1).auth, "Bearer home-token");

  server.health = only("http://cloud.test");
  await link.recheckApi();
  assert.equal(link.apiHost, "http://cloud.test");
  await net.apiClient.get("documents");
  assert.deepEqual([server.requests.at(-1).base, server.requests.at(-1).auth], ["http://cloud.test/api/", null]);

  // a slow answer from home brings a fresh token: it is home's, not the cloud's
  await link.saveSession({ host: "http://home.test", token: "home-token-2", userId: "u1" });
  assert.equal(await link.getSession("http://cloud.test"), null);
  server.health = only("http://home.test");
  await link.recheckApi();
  assert.equal((await link.getSession()).token, "home-token-2", "and it is still there on the way back");
});

test("a session stored by version 4 still works", async () => {
  secure.clear();
  secure.set("neuropal.session.v2", JSON.stringify({ host: "http://home.test", token: "old" }));
  const fresh = await import("../src/store/ApiLink.js?v4");
  assert.equal((await fresh.getSession("http://home.test")).token, "old");
});

test("a late health check doesn't undo a change of address", async () => {
  const slow = later();
  server.health = async (url) => {
    if (url.startsWith("http://home.test")) await slow.promise;
    return { ok: true, status: 200 };
  };
  const old = link.recheckApi();
  server.health = async () => ({ ok: true, status: 200 });
  await link.setApiOverride("http://new.test");
  assert.equal(link.apiHost, "http://new.test");
  slow.done();
  await old;
  await settle();
  assert.equal(link.apiHost, "http://new.test");
  await link.setApiOverride(null);
});

test("while an unreachable server is asked again, it still counts as unreachable", async () => {
  server.health = async () => ({ ok: false, status: 503 });
  await link.recheckApi();
  const seen = [];
  const off = link.subscribeApi((s) => seen.push(s.state));
  await link.recheckApi();
  await link.recheckApi();
  off();
  assert.deepEqual([...new Set(seen)], ["down"], "a banner that follows this never blinks");
  server.health = null;
  await link.recheckApi();
});

test("a typed address is the only one asked: out of reach, the app stays with it", async () => {
  server.health = only("http://own.test");
  await link.setApiOverride("http://own.test");
  assert.deepEqual(link.getApiStatus().candidates.map((c) => c.url), ["http://own.test"]);
  server.health = only("http://cloud.test"); // on the way: the own server is far, a public one answers
  await link.recheckApi();
  assert.deepEqual([link.apiHost, link.getApiStatus().state], ["http://own.test", "down"]);
  server.health = null;
  await link.setApiOverride(null);
});

test("while someone is here, only their own library takes over at another address", async () => {
  server.health = null;
  await link.recheckApi();
  await link.keepLibrary({ host: "http://home.test", userId: "u1" });
  // The other address is somebody else's server, or one that wants a sign-in.
  for (const me of [{ id: "u9" }, null]) {
    server.me = async () => me;
    server.health = only("http://cloud.test");
    await link.recheckApi();
    assert.deepEqual([link.apiHost, link.getApiStatus().state], ["http://home.test", "down"]);
  }
  // The same library under its other name; no token of the first goes there.
  await link.saveSession({ host: "http://home.test", token: "home-token", userId: "u1" });
  let sent = null;
  server.me = async (_host, headers) => ((sent = headers), { id: "u1" });
  await link.recheckApi();
  assert.deepEqual([link.apiHost, link.getApiStatus().state, sent], ["http://cloud.test", "ok", {}]);
  // The next start goes to the address where it was last.
  await link.keepLibrary({ host: "http://cloud.test", userId: "u1" });
  const fresh = await import("../src/store/ApiLink.js?library");
  await fresh.apiReady;
  assert.equal(fresh.apiHost, "http://cloud.test");
  // Nobody here: the first that answers.
  await link.keepLibrary(null);
  server.me = null;
  server.health = null;
  await link.recheckApi();
  assert.equal(link.apiHost, "http://home.test");
});

// ---- the app's start and sign-in ---------------------------------------------------

const store = configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
const phone = createPersistence({ store, kv: AsyncStorage, files: fileStore });

test("a new phone asks the server; the first answer decides", async () => {
  kv.clear();
  secure.clear();
  await phone.load();
  server.handler = async () => ({ status: 401, data: { error: "Missing token" } });
  session.startSession(store, phone);
  assert.equal(store.getState().auth.loggedIn, null);
  await settle();
  assert.equal(store.getState().auth.loggedIn, false);
});

test("sign-in: each account finds its own day, look and nothing of the other", async (t) => {
  const looks = { a: null, b: { skin: "signal", pal: { name: "Bea" }, updatedAt: "2026-01-01T10:00:00.000Z" } };
  const pushed = [];
  server.handler = async (r) => {
    if (r.url === "auth/login") {
      const id = r.body.email[0];
      return { data: { token: `token-${id}`, user: { id, email: r.body.email, name: id } } };
    }
    const id = r.auth?.slice(-1);
    if (r.url === "me/appearance" && r.method === "GET") return { data: { appearance: looks[id] } };
    if (r.url === "me/appearance") {
      pushed.push([id, r.body.appearance.pal.name]);
      looks[id] = r.body.appearance;
      return { data: { appearance: r.body.appearance } };
    }
    return { status: 404, data: {} };
  };
  startAppearanceSync(store);
  await session.signIn({ email: "a@x", password: "12345678" });
  await settle();
  store.dispatch(H.addTodo("A's to-do"));
  t.mock.timers.enable({ apis: ["setTimeout"] });
  store.dispatch(L.patchPal({ name: "Ada" }));
  t.mock.timers.tick(1600);
  await settle();
  t.mock.timers.reset();
  assert.deepEqual(pushed, [["a", "Ada"]]);

  await session.signOut();
  assert.equal(store.getState().auth.loggedIn, false);
  await session.signIn({ email: "b@x", password: "12345678" });
  await settle();
  assert.equal(store.getState().look.pal.name, "Bea", "B's own look from the server");
  assert.deepEqual(store.getState().home.todos, []);
  t.mock.timers.enable({ apis: ["setTimeout"] });
  t.mock.timers.tick(5000);
  await settle();
  t.mock.timers.reset();
  assert.deepEqual(pushed, [["a", "Ada"]], "A's look never went to B's account");

  await session.signOut();
  await session.signIn({ email: "a@x", password: "12345678" });
  assert.deepEqual(store.getState().home.todos.map((x) => x.title), ["A's to-do"]);
  assert.equal(store.getState().look.pal.name, "Ada");
});

test("the address changes while signing in: the session stays with the server that gave it", async () => {
  await session.signOut();
  const slow = later();
  server.handler = async () => {
    await slow.promise;
    return { data: { token: "from-home", user: { id: "a", email: "a@x" } } };
  };
  const trying = session.signIn({ email: "a@x", password: "12345678" });
  await settle();
  server.health = only("http://cloud.test");
  await link.recheckApi();
  slow.done();
  await assert.rejects(trying, /changed while you were signing in/);
  assert.equal(await link.getSession("http://cloud.test"), null);
  assert.equal((await link.getSession("http://home.test")).token, "from-home");
  server.health = null;
  await link.recheckApi();
});

test("who is here, asked before a sign-out, doesn't bring them back", async () => {
  const slow = later();
  server.handler = async (r) => {
    if (r.url === "auth/login") return { data: { token: "token-a", user: { id: "a", email: "a@x" } } };
    if (r.url !== "auth/me") return { status: 404, data: {} };
    await slow.promise;
    return { data: { id: "a", email: "a@x", token: "token-a2" } };
  };
  await session.signIn({ email: "a@x", password: "12345678" });
  const asked = session.enterServer(); // the question of the app's start
  await settle();
  await session.signOut();
  slow.done();
  await asked;
  assert.equal(store.getState().auth.loggedIn, false);
  assert.equal(await link.getSession(), null);
});

test("deleting the account: a wrong password changes nothing, the right one leaves nothing of it on the phone", async () => {
  const people = { a: "a@x", b: "b@x", c: "c@x" };
  server.handler = async (r) => {
    if (r.url === "auth/login") {
      const id = r.body.email[0];
      return { data: { token: `token-${id}`, user: { id, email: people[id], name: id } } };
    }
    if (r.url === "auth/delete-account") return r.body.password === "12345678" ? { data: { deleted: true } } : { status: 403, data: { error: "the password is not right" } };
    return { status: 404, data: {} };
  };
  const enter = async (id) => {
    await session.signIn({ email: people[id], password: "12345678" });
    await settle();
  };
  await enter("b");
  store.dispatch(H.addTodo("B's to-do"));
  await session.signOut();
  await enter("a");
  store.dispatch(N.addNote({ title: "A's note" }));
  await phone.flush();
  await settle();
  const mine = () => [...kv].filter(([, text]) => /A's to-do/.test(text)).length + [...disk].filter(([, text]) => /A's note/.test(text)).length;
  assert.equal(mine(), 2, "a to-do in the day, a note in its file");

  await assert.rejects(session.deleteAccount({ password: "wrong" }), (e) => e.field === "password" && e.message === "The password is not right.");
  assert.equal(store.getState().auth.loggedIn, true);
  assert.equal(mine(), 2);

  store.dispatch(H.addTodo("A's to-do, written just before"));
  await session.deleteAccount({ password: "12345678" });
  await settle();
  assert.equal(store.getState().auth.loggedIn, false);
  assert.equal(mine(), 0);
  assert.equal(await link.getSession(link.apiHost), null);

  await enter("c");
  assert.deepEqual(store.getState().home.todos, [], "the next one starts empty");
  await session.signOut();
  await enter("b");
  assert.deepEqual(store.getState().home.todos.map((x) => x.title), ["B's to-do"], "everyone else keeps theirs");

  // B, too, but the phone's storage fails right then: the next start finishes it.
  const { multiRemove } = AsyncStorage;
  AsyncStorage.multiRemove = async () => {
    throw new Error("database is locked");
  };
  await session.deleteAccount({ password: "12345678" });
  AsyncStorage.multiRemove = multiRemove;
  assert.equal(store.getState().auth.loggedIn, false);
  assert.ok([...kv].some(([, text]) => /B's to-do/.test(text)));
  const again = configureStore({ reducer: rootReducer, middleware: (g) => g({ immutableCheck: false, serializableCheck: false }) });
  const next = createPersistence({ store: again, kv: AsyncStorage, files: fileStore });
  await next.load();
  assert.equal(next.who(), null);
  assert.deepEqual(again.getState().home.todos, [], "it opens on nobody's things");
  assert.ok(![...kv].some(([, text]) => /B's to-do/.test(text)));
});

test("what a refused sign-in says stands under the right field", async () => {
  const refuse = (status, error) => (server.handler = async () => ({ status, data: { error } }));
  const failure = (options) => session.signIn({ email: "a@x", password: "12345678", ...options }).then(assert.fail, (e) => [e.field, e.message]);
  refuse(401, "invalid email or password");
  assert.deepEqual(await failure(), ["password", "Invalid email or password."]);
  refuse(409, "email already registered");
  assert.deepEqual(await failure({ create: true }), ["email", "Email already registered."]);
  refuse(403, "That invite code is not right");
  assert.deepEqual(await failure({ create: true }), ["inviteCode", "That invite code is not right."]);
  server.handler = async () => "offline";
  assert.deepEqual(await failure(), [null, "Can’t reach the server. Check your connection and try again."]);
});
