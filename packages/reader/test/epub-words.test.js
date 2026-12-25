// The words of a book's chapter without a page. That they are the page's words is
// checked in real browsers (e2e/books.test.mjs).
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { test } from "node:test";

import { chapterTokens } from "../src/epub-words.js";

const cases = JSON.parse(readFileSync(new URL("../fixtures/epub-cases.json", import.meta.url), "utf8"));
const { chapterWords } = createRequire(import.meta.url)("../../../neuropal-backend/src/services/epubWords.js");

for (const c of cases) {
  test(c.name, () => {
    const got = chapterTokens(c.xhtml);
    assert.deepEqual(got, c.want);
    assert.deepEqual(got.words, chapterWords(c.xhtml).words, "the server counts the same");
    assert.equal(got.kinds.length, got.words.length);
    assert.equal(got.pids.length, got.words.length);
  });
}

test("what the cases say, in words", () => {
  const of = (name) => cases.find((c) => c.name === name).want;
  const broken = of("words broken by markup");
  assert.deepEqual(broken.words.slice(0, 5), ["un", "likely", "events,", "T", "he"]);
  assert.ok(broken.glue.includes(1) && broken.glue.includes(4));
  const notes = of("notes and hidden text count but are quiet");
  const silent = notes.quiet.flatMap(([a, b]) => notes.words.slice(a, b + 1));
  assert.deepEqual(silent, ["3", "4", "note", "5", "Hidden", "words", "here", "and", "here", "gone"]);
  assert.equal(of("pictures, drawings and equations are one word each").kinds.filter((k) => k === "eq").length, 2);
  assert.deepEqual(of("nothing to read").words, []);
});

test("sloppy and hostile markup ends, quickly", () => {
  for (const bad of ["", "<", "<p", "<p>a < b & c</p", "<p>one<b>two</p>three", `<svg>${"<svg>".repeat(20000)}`, `<p ${"a='".repeat(50000)}`, "<!--".repeat(50000), `<p>${"&amp".repeat(100000)}</p>`]) {
    const t0 = performance.now();
    const t = chapterTokens(bad);
    assert.ok(performance.now() - t0 < 500, bad.slice(0, 20));
    assert.equal(t.words.length, t.pids.length);
  }
  assert.deepEqual(chapterTokens("<p>a < b & c</p>").words, ["a", "<", "b", "&", "c"]);
});
