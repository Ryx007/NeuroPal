// What the Dart and Swift ports of src/text.js are checked against. Whole
// documents in, everything that is made of them out (compactly).
import { chapterAt, chapterLengths, detectLanguage, equationText, looksLikeHeading, nextEquation, paragraphAfter, paragraphBefore, partAt, partBlocks, sentenceAfter, sentenceAt, sentenceBefore, shapeText } from "../src/text.js";

let seed = 5;
const rnd = (n) => (seed = (seed * 48271) % 2147483647) % n;
const WORDS = "the photon pair leaves crystal along two paths whose angles depend on wavelength and temperature so a detector must gate each arrival with care".split(" ");
const sentence = (n) => {
  const w = Array.from({ length: n }, () => WORDS[rnd(WORDS.length)]);
  return `${w[0][0].toUpperCase()}${w.join(" ").slice(1)}.`;
};
const prose = (sentences, len = 9) => Array.from({ length: sentences }, () => sentence(len)).join(" ");

const documents = () => {
  const book = [];
  const toc = [];
  for (let c = 0; c < 6; c++) {
    toc.push({ title: `${c + 1} Chapter about light`, startParagraph: book.length, startPage: c * 10 + 1 });
    book.push(`${c + 1} Chapter about light`);
    for (let i = 0; i < 4 + c * 3; i++) book.push(prose(3));
  }
  const heads = [];
  for (let c = 0; c < 4; c++) {
    heads.push(`Chapter ${c + 1}`);
    for (let i = 0; i < 6; i++) heads.push(prose(2));
  }
  return [
    { name: "nothing", data: { text: "" } },
    { name: "white space only", data: { text: " \n\n \u00a0 \n\n" } },
    { name: "plain", data: { title: "Plain", text: "One  two\nthree.\n\n\n Four\u00a0five\u2003six. \n\nSeven" } },
    {
      name: "equations",
      data: {
        text: [
          "The state $|\\psi\\rangle$, where $x_{1}^2 = \\frac{a}{b}$ (see $n$) holds.",
          "$$E = \\hbar\\omega$$",
          "\\[ \\hat{H}\\ket{n} = E_n \\ket{n} \\]",
          "$x$",
          "$$a$$ and $$b$$",
          "Prose with $$\\int_0^1 f$$ in the middle.",
          "〈∆X 2 a 〉= 1 2 e −2r",
          "$$",
          "$$ $$ x $$y$$",
          "An escaped \\$5 and $a\\$b$ end",
        ].join("\n\n"),
      },
    },
    {
      name: "money",
      data: { text: "Tickets cost $12 on the day. If you book now we will only charge $8 per person.\n\nFrom $5 to $10.\n\nIt was 5$ and 6$ then.\n\n$ 3 $ and $4$5 and $x$y" },
    },
    { name: "abbreviations", data: { text: "See Fig. 3 by Dr. A. Rossi et al. in the text. \"It works!\" he said. (Really?) Yes… no. approx. three e.g. this. End" } },
    { name: "contents", data: { title: "Book", text: book.join("\n\n"), toc, pageMap: [{ page: 1, startParagraph: 0 }, { page: 3, startParagraph: 9 }, { page: 3, startParagraph: 12 }, { page: 4, startParagraph: 13 }, { page: 90, startParagraph: 900 }], pageCount: 60 }, limits: { maxWords: 260, minWords: 60 } },
    { name: "contents that start late", data: { text: book.join("\n\n"), toc: toc.slice(1), pageCount: 60 }, limits: { maxWords: 5000 } },
    { name: "contents by page", data: { text: book.join("\n\n"), toc: toc.map((t) => ({ title: t.title, startPage: t.startPage })), pageMap: [], pageCount: 60 } },
    { name: "contents by page map", data: { text: book.join("\n\n"), toc: toc.map((t) => ({ title: `  ${t.title} `, startPage: t.startPage })), pageMap: toc.map((t) => ({ page: t.startPage, startParagraph: t.startParagraph })), pageCount: 60 } },
    { name: "contents that don't fit", data: { text: "One.\n\nTwo.", toc: [{ title: "A", startParagraph: 0 }, { title: "B", startParagraph: 0 }], pageMap: "x", pageCount: null } },
    { name: "headings found", data: { text: heads.join("\n\n") }, limits: { maxWords: 100, minWords: 30 } },
    { name: "no chapters, long", data: { text: Array.from({ length: 40 }, () => prose(2)).join("\n\n") }, limits: { maxWords: 150, minWords: 40 } },
    { name: "a wall of text", data: { text: `${prose(40)}\n\n${Array.from({ length: 300 }, () => "word").join(" ")}\n\nShort with $x$. ${prose(30)}` }, limits: { longParagraph: 60 } },
  ];
};

const packed = (d) => ({
  words: d.words.join("\u241f"),
  silent: d.equations.map((e) => [e.word, e.tex]),
  paragraphs: d.paragraphs.map((p) => [p.start, p.end, p.canonical, p.kind]),
  texts: d.paragraphs.map((p) => p.text.slice(0, 40)),
  ends: Array.from(d.ends, (v, i) => (v ? i : -1)).filter((i) => i >= 0),
  chapters: d.chapters.map((c) => [c.title, c.start, c.end]),
  parts: d.parts.map((p) => [p.start, p.end, p.first, p.last]),
  anchors: d.anchors.map((a) => [a.page, a.position]),
});

export function buildTextCases() {
  seed = 5;
  const docs = documents().map(({ name, data, limits }) => {
    const d = shapeText(data, limits || {});
    const probes = [...new Set([0, 1, 7, 40, 200, d.words.length - 1, d.words.length + 5])].filter((i) => i >= 0);
    return {
      name,
      data,
      limits: limits || {},
      out: packed(d),
      lengths: chapterLengths(d).map((c) => c.words),
      at: probes.map((i) => [i, partAt(d, i), chapterAt(d, i)]),
      moves: d.words.length ? probes.map((i) => [i, ...sentenceAt(d.ends, i), sentenceBefore(d.ends, i), sentenceAfter(d.ends, i), paragraphBefore(d.paraOf, i), paragraphAfter(d.paraOf, i)]) : [],
      blocks: partBlocks(d, d.parts.length - 1).slice(0, 12),
    };
  });
  const equations = ["$a$", "a $b c$ d", "$ a$", "$a $", "$a$1", "$$a$$", "$$$$", "\\$a$b$", "$a\\$b$", "no", "$", "$$a", "x$$y$$z"].map((s) => [s, nextEquation(s, 0)]);
  const shown = [
    "\\frac{1}{2}", "x_{10}^{-1}", "\\alpha\\beta \\Gamma", "\\hat{a}^{\\dagger}", "\\hat H", "\\sqrt{2} \\sqrt x", "\\braket{a|b} \\ket{0} \\bra{1}", "e^{-i\\omega t}", "x^2 y_i z_{ij}",
    "\\mathrm{SPDC} \\text{ and }", "\\left( a \\right)", "\\rightarrow \\to", "\\unknown{x}", "", "{}", "\\bar{x} \\vec{v} \\dot{q} \\tilde{y}", "a\\,b\\;c", "\\constructor", "x^{abc}",
  ].map((t) => [t, equationText(t)]);
  const headings = ["Chapter 1", "Chapters", "1. Introduction", "1 introduction", "INTRODUCTION", "ABSTRACT AND MORE", "A", "Introduzione", "Conclusion", "This is a sentence.", "12 Monkeys", "123 Monkeys", "Part of it", "x".repeat(71)].map((s) => [s, looksLikeHeading(s)]);
  const say = (s, n = 1) => Array.from({ length: n }, () => s).join(" ").split(" ");
  const languages = [
    say("the state of the photon is measured in the basis that we choose and it can not be known", 5),
    say("la misura della polarizzazione dei fotoni è fatta con un cristallo che non è lineare e di alta qualità per il segnale", 5),
    say("die Messung der Zustände ist mit dem Detektor auf eine Weise verbunden die nicht von uns gewählt wird und das ist gut", 5),
    say("la mesure de la polarisation des photons est faite dans une base que nous avons choisie et qui est stable pour les mesures", 5),
    say("la medida de la polarización de los fotones se hace en una base que no es la misma por el ruido y con más señal", 5),
    say("измерение состояния фотона", 9),
    say("ফোটনের অবস্থা মাপা হয়", 9),
    say("光子 の 状態 を 測定 する", 9),
    say("x y z 1 2 3", 9),
    [],
    ["the"],
  ].map((w) => [w.join(" "), detectLanguage(w.filter(Boolean))]);
  return { docs, equations, shown, headings, languages };
}
