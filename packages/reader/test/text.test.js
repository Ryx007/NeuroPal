import assert from "node:assert/strict";
import { test } from "node:test";

import { chapterAt, detectLanguage, equationText, nextEquation, paragraphsOf, partAt, partBlocks, sentenceAt, shapeText } from "../src/text.js";

const doc = (text, more = {}, limits) => shapeText({ text, ...more }, limits);

test("every word of the text is there once, in order, whatever the chapters are", () => {
  const paras = Array.from({ length: 300 }, (_, i) => `Paragraph ${i} has $x_${i}$ and some words.`);
  const text = paras.join("\n\n");
  const toc = Array.from({ length: 9 }, (_, i) => ({ title: `C${i}`, startParagraph: i * 30 + 3 }));
  const plain = doc(text);
  const book = doc(text, { toc }, { maxWords: 200, minWords: 20 });
  assert.deepEqual(book.words, plain.words);
  assert.equal(plain.words.length, 300 * 7);
  assert.equal(plain.words[3], "x₀");
  assert.equal(plain.speech[3], "equation");
  assert.equal(book.parts[0].start, 0);
  book.parts.forEach((p, i) => assert.equal(p.end, i + 1 < book.parts.length ? book.parts[i + 1].start : book.words.length));
  assert.ok(book.parts.every((p) => p.end - p.start <= 230));
});

test("two prices are no equation", () => {
  const d = doc("Tickets cost $12 on the day. If you book now we will only charge $8 per person.");
  assert.equal(d.equations.length, 0);
  assert.equal(d.words.length, 17);
  assert.ok(d.words.includes("$12") && d.words.includes("$8"));
  assert.deepEqual(nextEquation("it is $5 or $x$ here", 0), { start: 12, end: 15, tex: "x", display: false });
});

test("a paragraph of two display equations is not one broken equation", () => {
  const d = doc("$$a$$ and $$b$$\n\n$$c = d$$");
  assert.deepEqual(d.words, ["a", "and", "b", "c = d"]);
  assert.deepEqual(d.paragraphs.map((p) => p.kind), ["text", "math"]);
  assert.deepEqual(partBlocks(d, 0), [
    { kind: "text", parts: [{ tex: "a", show: "a", display: true }, " and ", { tex: "b", show: "b", display: true }] },
    { kind: "math", tex: "c = d", show: "c = d" },
  ]);
});

test("what the page gets says the same words as the model", () => {
  const d = doc("The state $x$, where (see $y$) it holds.\n\n〈∆X 2 a 〉= 1 2 e −2r\n\nPlain words here.");
  const count = partBlocks(d, 0).reduce((n, b) => {
    const words = (s) => (s.match(/\S+/g) || []).length;
    if (b.kind === "math") return n + 1;
    return n + (b.parts ? b.parts.reduce((k, p) => k + (typeof p === "string" ? words(p) : 1), 0) : words(b.text));
  }, 0);
  assert.equal(count, d.words.length);
});

test("a paper is one piece; a book has one per chapter; a long chapter is cut evenly", () => {
  const p = Array.from({ length: 100 }, () => "Ten words are in this sentence so it is easy.").join(" ");
  const text = Array.from({ length: 40 }, () => p).join("\n\n"); // 40 000 words
  const toc = [0, 1, 2, 10, 38].map((startParagraph, i) => ({ title: `Chapter ${i}`, startParagraph }));
  const d = doc(text, { toc });
  assert.deepEqual(d.chapters.map((c) => c.start), [0, 1000, 2000, 10000, 38000]);
  // the first three are short and flow on; 10 000 to 38 000 is cut in three
  assert.equal(d.parts[0].start, 0);
  assert.ok(d.parts.some((x) => x.start === 2000) && d.parts.some((x) => x.start === 10000));
  assert.ok(d.parts.every((x) => x.end - x.start <= 12200), JSON.stringify(d.parts));
  assert.equal(doc(text.slice(0, 40000)).parts.length, 1);
  assert.equal(chapterAt(d, 9999), 2);
  assert.equal(d.parts[partAt(d, 12345)].start <= 12345, true);
});

test("a wall of text is broken at the end of a sentence, and still counts the same", () => {
  const wall = Array.from({ length: 60 }, () => "Ten words are in this sentence so it is easy.").join(" ");
  const d = doc(wall);
  assert.ok(d.paragraphs.length >= 3);
  assert.ok(d.paragraphs.every((p) => p.text.endsWith(".") && p.end - p.start <= 170));
  assert.equal(d.words.length, 600);
  assert.equal(d.paragraphs.map((p) => p.text).join(" "), wall);
});

test("printed pages point at words; the contents' own heading is a heading", () => {
  const d = doc("Front.\n\n1 Light\n\nText here.\n\n2 Time\n\nMore text.", { toc: [{ title: "Light", startParagraph: 1 }, { title: "2 Time", startParagraph: 3 }], pageMap: [{ page: 5, startParagraph: 3 }, { page: 1, startParagraph: 0 }], pageCount: 9 });
  assert.deepEqual(d.chapters.map((c) => [c.title, c.start]), [["Beginning", 0], ["Light", 1], ["2 Time", 5]]);
  assert.deepEqual(d.anchors, [{ page: 1, position: 0 }, { page: 5, position: 5 }]);
  assert.deepEqual(d.paragraphs.map((p) => p.kind), ["text", "text", "text", "heading", "text"]);
});

test("sentences: abbreviations and initials don't end one", () => {
  const d = doc("See Fig. 3 by Dr. A. Rossi et al. in the text. Then more.");
  assert.deepEqual(sentenceAt(d.ends, 2), [0, 11]);
  assert.deepEqual(sentenceAt(d.ends, 12), [12, 13]);
});

test("shaping a 700-page book is quick, and so is a hostile text", () => {
  const p = "A detector must gate each arrival with care before the correlation $g^{(2)}(\\tau)$ becomes visible above accidental light.";
  const t0 = performance.now();
  const d = doc(Array.from({ length: 13000 }, () => p).join("\n\n"));
  assert.ok(d.words.length > 200000);
  assert.ok(performance.now() - t0 < 2500, `${performance.now() - t0} ms`);
  const t1 = performance.now();
  doc("$ ".repeat(400000));
  doc("$a ".repeat(400000));
  doc("\\$".repeat(400000));
  doc(`$$${"a$ ".repeat(300000)}`);
  assert.ok(performance.now() - t1 < 4000, `${performance.now() - t1} ms`);
});

test("the language of a text, for the voice", () => {
  assert.equal(detectLanguage("the state of the photon is in the crystal and it can not be known".split(" ")), "en");
  assert.equal(detectLanguage("lo stato del fotone è nel cristallo e non si può sapere con la misura che è fatta di luce".split(" ")), "it");
  assert.equal(detectLanguage(["12", "x", "=", "7"]), null);
});

test("small things", () => {
  assert.deepEqual(paragraphsOf("a\n\n\n b\nc \n\n"), ["a", "b c"]);
  assert.equal(equationText("\\frac{\\hat{a}}{2}"), "â/2".normalize("NFD"));
  assert.equal(equationText("\\frac{a+b}{\\sqrt{x^{2}}}"), "(a+b)/√(x²)");
  assert.equal(equationText("e^{-\\frac{t}{\\tau}} \\hat{a}^{\\dagger}"), "e^(-t/τ) â†".normalize("NFD"));
  assert.equal(doc("").words.length, 0);
  assert.deepEqual(partBlocks(doc(""), 0), []);
  assert.equal(partAt(doc(""), 4), 0);
});
