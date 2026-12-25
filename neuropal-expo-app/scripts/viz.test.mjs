// The simulations' page. Some of its scripts are written by AI.
import assert from "node:assert/strict";
import { test } from "node:test";

import { VIZ_TEMPLATES, buildVizPage } from "../src/data/vizTemplates.js";

const palette = { surface: "#131313", text: "#fff", textMuted: "#aaa", accentText: "#f88", accentFill: "#f88", line: "#444", outline: "#555", surfaceContainer: "#222", dark: true, shape: {}, fonts: {} };

test("every simulation's page is kept off the network, before anything in it runs", () => {
  for (const { id, spec } of [...VIZ_TEMPLATES, { id: "made by AI", spec: { blurb: "", sliders: [], script: "fetch('https://example.org')" } }]) {
    const page = buildVizPage(spec, palette);
    const policy = /<meta http-equiv="Content-Security-Policy" content="([^"]+)">/.exec(page);
    assert.ok(policy && policy.index < page.search(/<style|<script/), id);
    assert.ok(policy[1].startsWith("default-src 'none';"), id);
    assert.doesNotMatch(policy[1], /https?:|\*|connect-src|unsafe-eval/, id);
  }
});
