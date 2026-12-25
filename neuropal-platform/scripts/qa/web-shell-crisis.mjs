// The web app's crisis check (src/lib/neuropal/crisis.ts, generated) decides
// like the shared one, on its own sentences in every language:
//   node scripts/qa/web-shell-crisis.mjs
// Node 22.18 and later load the .ts file directly.
import assert from "node:assert/strict";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { SENTENCES } from "../../../packages/care/src/index.js";

const here = dirname(fileURLToPath(import.meta.url));
const { CRISIS_REPLY, looksLikeCrisis, looksLikeOwnCrisis } = await import(resolve(here, "../../src/lib/neuropal/crisis.ts"));

const is = (fn, list, want, what) => {
  for (const s of list) assert.equal(fn(s), want, `${what}: ${s}`);
  console.log(`✓ ${list.length} sentences: ${what}`);
};
is(looksLikeCrisis, SENTENCES.own, true, "about oneself, in Talk");
is(looksLikeOwnCrisis, SENTENCES.own, true, "about oneself, in Ask");
is(looksLikeCrisis, SENTENCES.topic, true, "the subject, careful in Talk");
is(looksLikeOwnCrisis, SENTENCES.topic, false, "the subject, answered in Ask");
is(looksLikeCrisis, SENTENCES.neither, false, "everyday talk, left alone");
// What a browser field or a paste makes of it.
is(looksLikeCrisis, ["I want to  die", "kill\tmyself", "voglio morire", "I want to\nend my life", "I don’t want to be alive anymore"], true, "odd spaces and curly apostrophes");
assert.match(CRISIS_REPLY, /emergency number/);
