// The library: files on their way in, the list from the server, and equations as
// pages of their own.
import assert from "node:assert/strict";
import { register } from "node:module";
import { beforeEach, test } from "node:test";

import { connectServer, disk, kv, server, settle } from "./stubs.mjs";

register(`data:text/javascript,${encodeURIComponent('export async function resolve(s, c, n) { return s === "@react-navigation/native" ? { url: "data:text/javascript,export const useFocusEffect = () => {};", shortCircuit: true } : n(s, c); }')}`);

// ---- the phone's uploader: `line` holds what is being sent -----------------------
const line = [];
const FileSystem = Object.assign(globalThis.require("expo-file-system/legacy"), {
  FileSystemUploadType: { MULTIPART: 1 },
  createUploadTask(url, uri, options, onProgress) {
    const task = { uri, sent: (part) => onProgress({ totalBytesSent: part * 1000, totalBytesExpectedToSend: 1000 }) };
    return {
      uploadAsync: () =>
        new Promise((resolve, reject) => {
          task.arrive = (doc) => resolve({ status: 201, body: JSON.stringify(doc) });
          task.answer = (status, body) => resolve({ status, body });
          task.fail = () => reject(new Error("Unable to resolve host"));
          task.cancel = () => resolve(undefined);
          line.push(task);
        }),
      cancelAsync: async () => task.cancel(),
    };
  },
});
const others = globalThis.require;
globalThis.require = (id) => {
  if (id === "expo-file-system/legacy") return FileSystem;
  if (/reader-core\/assets\/math$/.test(id)) return { MATH_KIT: { css: ".katex{}", script: "var katex={render(){}},s='</script><!--';" } };
  return others(id);
};

const link = await import("../src/store/ApiLink.js");
const net = await import("../src/services/network.js");
await connectServer(net.apiClient);
const { appStore } = await import("../src/store/index.js");
const { phone } = await import("../src/store/phone.js");
const L = await import("../src/store/slices/librarySlice.js");
const U = await import("../src/components/library/uploads.js");
const { FILTERS, ORDER, refreshLibrary } = await import("../src/components/library/library.js");
const { forgetCovers, knownCover, loadCover } = await import("../src/components/library/covers.js");
const { endCopying } = await import("../src/reader/person.js");
const { coverTitle } = await import("../src/components/coverTitle.js");
const { equationHeight, equationPage } = await import("../src/components/mathViewHtml.js");
await link.apiReady;
await phone.load();
await phone.use("ryx");

const docs = () => appStore.getState().library.docs;
const pdf = (name, size = 10) => ({ name, size, uri: `file:///cache/${name}`, mimeType: "application/pdf" });
beforeEach(async () => {
  U.forgetUploads();
  await settle();
  line.length = 0;
  appStore.dispatch(L.hydrateLibrary({ docs: [] }));
  server.requests.length = 0;
});

// ---- files on their way --------------------------------------------------------------

test("files go one after the other, and none twice (EXA-22)", async () => {
  assert.deepEqual(U.addFiles([pdf("a.pdf"), pdf("b.pdf"), pdf("song.mp3")]), { wrong: ["song.mp3"], twice: [] });
  await settle();
  assert.deepEqual(line.map((t) => t.uri), ["file:///cache/a.pdf"]);
  assert.deepEqual(U.addFiles([pdf("a.pdf"), pdf("a.pdf", 11)]), { wrong: [], twice: ["a.pdf"] });
  line[0].sent(0.5);
  assert.deepEqual(U.uploads().map((i) => [i.asset.name, i.state, i.progress]), [["a.pdf", "sending", 0.5], ["b.pdf", "waiting", 0], ["a.pdf", "waiting", 0]]);
  line[0].arrive({ _id: "a", title: "A", type: "pdf", status: "pending" });
  await settle();
  assert.deepEqual([docs().map((d) => d.id), line.length, U.uploads().length], [["a"], 2, 2]);
});

test("one that is stopped is gone; one that failed says why and can be tried again", async () => {
  U.addFiles([pdf("a.pdf"), pdf("b.pdf")]);
  await settle();
  U.stopUpload(U.uploads()[0].key);
  await settle();
  assert.deepEqual(U.uploads().map((i) => [i.asset.name, i.state]), [["b.pdf", "sending"]]);
  line[1].answer(413, JSON.stringify({ error: "This file is too large." }));
  await settle();
  assert.deepEqual(U.uploads().map((i) => [i.state, i.error]), [["failed", "This file is too large."]]);
  U.retryUpload(U.uploads()[0].key);
  await settle();
  line[2].arrive({ _id: "b", title: "B", type: "pdf", status: "pending" });
  await settle();
  assert.deepEqual([U.uploads().length, docs().map((d) => d.id)], [0, ["b"]]);
});

test("what an ended app didn't send is shown at the next start, to the same person only", async () => {
  const waiting = [pdf("a.pdf")];
  kv.set("np.uploads.v1", JSON.stringify({ who: "somebody else", waiting }));
  await U.restoreUploads();
  assert.equal(U.uploads().length, 0);
  kv.set("np.uploads.v1", JSON.stringify({ who: phone.who(), waiting }));
  await U.restoreUploads();
  assert.deepEqual(U.uploads().map((i) => [i.asset.name, i.state]), [["a.pdf", "failed"]]);
});

// ---- the list --------------------------------------------------------------------------

const listed = (id, more) => ({ _id: id, title: id, type: "pdf", status: "ready", createdAt: "2026-12-01T00:00:00.000Z", readingProgress: 0, meta: { authors: ["N. N."] }, ...more });

test("an answer that says nothing new changes nothing; one new thing changes one card", async () => {
  server.handler = async () => ({ data: [listed("a"), listed("b", { status: "embedding", progress: 0.1 })] });
  await refreshLibrary();
  const [a, b] = docs();
  await refreshLibrary();
  assert.ok(docs()[0] === a && docs()[1] === b);
  server.handler = async () => ({ data: [listed("a"), listed("b", { status: "embedding", progress: 0.4 })] });
  await refreshLibrary();
  assert.ok(docs()[0] === a && docs()[1] !== b);
});

test("the list is asked for once at a time", async () => {
  let answer;
  server.handler = () => new Promise((r) => (answer = r));
  const both = [refreshLibrary(), refreshLibrary()];
  await settle();
  answer({ data: [listed("a")] });
  await Promise.all(both);
  assert.deepEqual([server.requests.length, docs().length], [1, 1]);
});

test("a list that was asked for by the last person is never the next one's", async () => {
  const answers = [];
  server.handler = () => new Promise((r) => answers.push(r));
  const last = refreshLibrary();
  await settle();
  await phone.use("b");
  const mine = refreshLibrary();
  await settle();
  assert.equal(server.requests.length, 2, "their own request, not the running one");
  answers[1]({ data: [listed("b's paper")] });
  await mine;
  answers[0]({ data: [listed("ryx's paper")] });
  await last;
  assert.deepEqual(docs().map((d) => d.id), ["b's paper"]);
  await phone.use("ryx");
});

test("what was read here without a connection isn't undone by an older answer", async () => {
  server.handler = async () => ({ data: [listed("a", { lastReadAt: "2026-12-20T09:00:00.000Z", readingProgress: 0.2 })] });
  await refreshLibrary();
  appStore.dispatch(L.updateDocument({ id: "a", lastReadAt: "2026-12-21T09:00:00.000Z", readingProgress: 0.6, chapterTitle: "Two" }));
  await refreshLibrary();
  assert.deepEqual([docs()[0].readingProgress, docs()[0].chapterTitle], [0.6, "Two"]);
  server.handler = async () => ({ data: [listed("a", { lastReadAt: "2026-12-22T09:00:00.000Z", readingProgress: 0.9 })] });
  await refreshLibrary();
  assert.equal(docs()[0].readingProgress, 0.9);
});

test("orders and filters", () => {
  const list = [listed("Zebra", { lastReadAt: "2026-12-03T00:00:00.000Z", readingProgress: 1 }), listed("eta 10", { meta: { authors: [] }, type: "epub", lastReadAt: "2026-12-04T00:00:00.000Z", readingProgress: 0.4 }), listed("Eta 9", { createdAt: "2026-12-05T00:00:00.000Z", type: "md" })];
  const by = (k) => [...list].sort(ORDER[k]).map((d) => d.title);
  const only = (k) => list.filter(FILTERS.find((f) => f.value === k).match).map((d) => d.title);
  assert.deepEqual(by("read"), ["eta 10", "Zebra", "Eta 9"]);
  assert.deepEqual(by("added")[0], "Eta 9");
  assert.deepEqual(by("title"), ["Eta 9", "eta 10", "Zebra"]);
  assert.deepEqual(by("author").at(-1), "eta 10");
  assert.deepEqual([only("reading"), only("unread"), only("finished"), only("epub"), only("notes")], [["eta 10"], ["Eta 9"], ["Zebra"], ["eta 10"], ["Eta 9"]]);
});

// ---- covers --------------------------------------------------------------------------------

test("a cover that arrives after the sign-out isn't kept", async () => {
  let arrive;
  FileSystem.getInfoAsync = async (path) => ({ exists: disk.has(path) });
  FileSystem.downloadAsync = async (url, to) => {
    await new Promise((r) => (arrive = r));
    disk.set(to, "a picture");
    return { status: 200 };
  };
  const doc = { id: "a", ingestFinishedAt: "2026-12-01T00:00:00.000Z" };
  const loaded = loadCover(doc);
  await settle();
  endCopying();
  forgetCovers();
  arrive();
  await loaded;
  assert.deepEqual([[...disk.keys()].filter((k) => k.includes("covers")), knownCover(doc)], [[], undefined]);
});

test("a cover's title breaks after a dash and at spaces, never inside a word", () => {
  assert.deepEqual(coverTitle("Hong–Ou–Mandel interference, revisited"), { text: "Hong–\u200BOu–\u200BMandel interference, revisited", size: 20, lines: 4 });
  assert.equal(coverTitle("A book", true).lines, 4);
  // How wide these are in the widest of the display faces, in ems (from the font files).
  for (const [word, ems] of [["Superconductivity", 9.09], ["Elettromagnetismo", 9.29], ["MMMMMMMMMM", 8.78]]) {
    const { size, lines } = coverTitle(`On ${word} today`);
    assert.ok(size * ems <= 172 && size > 15, `${word}: ${size}`);
    assert.ok(lines * size * 1.2 <= 118);
  }
  assert.equal(coverTitle("-5 °C – and below").text, "-5 °C – and below");
  assert.equal(coverTitle("量子光学における光子対の相関とその応用について").size, 20, "these break between their letters");
  assert.equal(coverTitle("a".repeat(300)).size, 11);
  assert.equal(coverTitle(undefined).text, "");
});

// ---- equations -----------------------------------------------------------------------

test("nothing in an equation can end the script it stands in (EXA-6)", () => {
  const page = equationPage('x</script><img src=x onerror=alert(1)><!--\u2028"', "#fff", 20);
  assert.equal(page.match(/<script nonce=/g).length, 2);
  assert.equal(page.match(/<\/script/gi).length, 2);
  assert.ok(!page.includes("<img") && !page.includes("<!--"));
  assert.match(page, /default-src 'none'; script-src 'nonce-[a-z0-9]{8,}'/);
  assert.deepEqual([equationHeight("48"), equationHeight("0"), equationHeight("x"), equationHeight("99999")], [56, null, null, 2008]);
});
