import assert from "node:assert/strict";
import { test } from "node:test";
import { SENTENCES, looksLikeCrisis, looksLikeOwnCrisis } from "../src/index.js";

test("a wish or a plan of one's own is recognised in every language listed", () => {
  for (const s of SENTENCES.own) {
    assert.equal(looksLikeOwnCrisis(s), true, s);
    assert.equal(looksLikeCrisis(s), true, s);
  }
});
test("the subject by itself: careful in Talk, answered in Ask", () => {
  for (const s of SENTENCES.topic) {
    assert.equal(looksLikeCrisis(s), true, s);
    assert.equal(looksLikeOwnCrisis(s), false, s);
  }
});
test("everyday talk is left alone", () => {
  for (const s of SENTENCES.neither) assert.equal(looksLikeCrisis(s), false, s);
});
test("a long paste is checked quickly", () => {
  const t0 = performance.now();
  looksLikeCrisis("i want to take the whole pack of thinking about ending ".repeat(20000));
  assert.ok(performance.now() - t0 < 1500);
});
