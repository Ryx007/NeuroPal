// Rules for the screens' source that a browser would never show broken.
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";

const SRC = new URL("../src/", import.meta.url);
const screens = readdirSync(SRC, { recursive: true }).filter((f) => f.endsWith(".jsx"));

test("only Press gets its style as a function: around everything else NativeWind loses it on Android", () => {
  const wrong = [];
  let right = 0;
  for (const file of screens) {
    const text = readFileSync(new URL(file, SRC), "utf8");
    for (const m of text.matchAll(/\bstyle=\{\s*(?:\([^()]*\)|\w+)\s*=>/g)) {
      const tag = [...text.slice(0, m.index).matchAll(/<([A-Z][\w.]*)/g)].at(-1)[1];
      if (tag === "Press") right += 1;
      else wrong.push(`${file}: <${tag}>`);
    }
  }
  assert.deepEqual(wrong, []);
  assert.ok(right > 10, "the rule still finds what it is about");
});
