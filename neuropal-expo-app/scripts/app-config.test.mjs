// What app.json promises the phone. Each line here was wrong once.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const { expo } = JSON.parse(readFileSync(new URL("../app.json", import.meta.url), "utf8"));

test("Back goes back on every Android", () => {
  // With it on, Android 13 to 15 no longer ask React Native (0.83 answers them
  // from Android 16 on): Back in the reader closed the whole app.
  assert.equal(expo.android.predictiveBackGestureEnabled, false);
});

test("the day, the dump and Pal's chat stay out of a cloud backup", () => {
  assert.equal(expo.android.allowBackup, false);
});
