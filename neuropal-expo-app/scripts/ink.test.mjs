// Handwriting on a note's page (src/utils/ink.js) and what is shared of it.
import assert from "node:assert/strict";
import { test } from "node:test";

import "./stubs.mjs";

const ink = await import("../src/utils/ink.js");
const { noteMarkdown, noteSvg } = await import("../src/utils/noteExport.js");

const line = (points, more) => ({ points, color: "#ffffff", width: 4, ...more });

test("the eraser meets a fast stroke between its points, and leaves its neighbours", () => {
  const fast = line([[0, 0], [300, 0]]);
  assert.ok(ink.touches(fast, 150, 10, 14));
  assert.ok(!ink.touches(fast, 150, 40, 14));
  assert.ok(!ink.touches(fast, 330, 0, 14));
  assert.ok(ink.touches(line([[50, 50]]), 55, 55, 14), "a dot");
  const corner = line([[0, 0], [100, 0], [100, 100]]);
  assert.ok(!ink.touches(corner, 40, 60, 14), "inside its box but not on it");
});

test("a long page is drawn in tiles; a stroke over an edge is in both", () => {
  const across = line([[10, 790], [10, 810]]);
  const low = line([[10, 1700], [20, 1710]]);
  const tiles = ink.tilesOf([across, low], 800);
  assert.deepEqual([...tiles.keys()].sort(), [0, 1, 2]);
  assert.deepEqual(tiles.get(0), [across]);
  assert.deepEqual(tiles.get(1), [across]);
  assert.deepEqual(tiles.get(2), [low]);
});

test("the page reaches as far as what is on it, a long text box included", () => {
  const block = { id: "b", type: "text", x: 16, y: 100, w: -1, content: "…" };
  assert.deepEqual(ink.reachOf({ blocks: [block], strokes: [line([[700, 40]])] }, { b: 3000 }), { right: 700, bottom: 3100 });
  assert.deepEqual(ink.reachOf({ blocks: [], strokes: [] }), { right: 0, bottom: 0 });
});

test("ink written on a dark page can be seen on a light one, and the other way round", () => {
  assert.equal(ink.colorOn("#f2f2f2", "#ffffff", "#1a1a1a"), "#1a1a1a");
  assert.equal(ink.colorOn("#1a1a1a", "#000000", "#eeeeee"), "#eeeeee");
  assert.equal(ink.colorOn("#b3261e", "#ffffff", "#1a1a1a"), "#b3261e", "a colour that shows stays");
  assert.equal(ink.colorOn("rgba(242,242,242,0.4)", "#ffffff", "#1a1a1a"), "rgba(26,26,26,0.4)", "the highlighter stays see-through");
});

test("a note without a title goes by its first line; an old typed note opens as a page", () => {
  assert.equal(ink.nameOf({ kind: "canvas", title: " ", blocks: [{ y: 80, content: "later" }, { y: 10, content: "\n## **Lecture 4**\n- losses" }] }), "Lecture 4");
  assert.equal(ink.nameOf({ kind: "canvas", title: "Mine", blocks: [] }), "Mine");
  assert.equal(ink.pageOf({ kind: "typed", contentMarkdown: "old text" }).blocks[0].content, "old text");
  assert.ok(ink.isEmpty({ kind: "canvas", title: "", blocks: [{ content: "  " }], strokes: [] }));
  assert.ok(!ink.isEmpty({ kind: "canvas", title: "", blocks: [], strokes: [line([[1, 1]])] }));
});

test("shared: words in reading order with a mark for handwriting; nothing in a note can break the drawing", () => {
  const blocks = [{ id: "2", x: 0, y: 500, w: -1, content: "second" }, { id: "1", x: 0, y: 0, w: -1, content: "a < b & \"c\"" }];
  const strokes = [line([[0, 200], [9, 209]]), line([[0, 230], [9, 239]], { color: '"/><script>' })];
  assert.equal(noteMarkdown({ blocks, strokes }), 'a < b & "c"\n\n[handwriting]\n\nsecond');
  const svg = noteSvg({ blocks, strokes, width: 400, height: 600 });
  assert.match(svg, /a &lt; b &amp; &quot;c&quot;/);
  assert.ok(!svg.includes("<script>"));
});
