// Rules for the screens' source that a browser would never show broken.
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";

const SRC = new URL("../src/", import.meta.url);
const screens = readdirSync(SRC, { recursive: true }).filter((f) => f.endsWith(".jsx"));

/** The opening tags of `name` in a file. */
function tags(text, name) {
  const out = [];
  for (const m of text.matchAll(new RegExp(`<${name}\\b`, "g"))) {
    let end = m.index;
    for (let depth = 0; end < text.length; end += 1) {
      if (text[end] === "{") depth += 1;
      else if (text[end] === "}") depth -= 1;
      else if (text[end] === ">" && depth === 0) break;
    }
    out.push(text.slice(m.index, end));
  }
  return out;
}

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

// Android doesn't make a View that shows nothing. When it gets a colour later it is
// made with the colour alone: no radius, no opacity. A border, being pressable or
// collapsable={false} make it from the start.
test("a View that is transparent at times exists all the time", () => {
  const wrong = [];
  let right = 0;
  for (const file of screens) {
    for (const tag of tags(readFileSync(new URL(file, SRC), "utf8"), "View")) {
      if (!/backgroundColor:[^,}]*"transparent"/.test(tag)) continue;
      if (/borderWidth|collapsable=\{false\}/.test(tag)) right += 1;
      else wrong.push(`${file}: ${tag.replace(/\s+/g, " ").slice(0, 90)}`);
    }
  }
  assert.deepEqual(wrong, []);
  assert.ok(right > 3, "the rule still finds what it is about");
});
