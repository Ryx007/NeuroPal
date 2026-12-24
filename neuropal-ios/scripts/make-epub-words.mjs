#!/usr/bin/env node
// Writes what the server counts as the words of an EPUB chapter
// (neuropal-backend/src/services/epubWords.js) into the fixture that the
// Swift port is checked against (NPReading/ChapterWords.swift):
//   node neuropal-ios/scripts/make-epub-words.mjs
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const ios = join(dirname(fileURLToPath(import.meta.url)), "..");
const { chapterWords } = createRequire(import.meta.url)(join(ios, "../neuropal-backend/src/services/epubWords.js"));
const core = join(ios, "Packages/NeuroPalCore");
const book = (n) => readFileSync(join(core, "Sources/NPCore/Mock/MockBook", n), "utf8");
const page = (body, head = "<title>T</title>") => `<?xml version="1.0"?>\n<html xmlns="http://www.w3.org/1999/xhtml"><head>${head}</head>\n<body class="x">${body}</body></html>`;

const samples = [
  book("ch1.xhtml"), book("ch2.xhtml"), book("ch3.xhtml"),
  "", "no tags at all", "<p>no body</p> <p>two  paragraphs</p>", "<body", "<body>", "<body id='b' data-x='>'>after a quoted &gt;</body> behind it",
  page("<p>One <i>un</i>likely word, and <b>two</b> more.</p><p>H<sub>2</sub>O</p>", "<title/>"),
  page("<h1>Title</h1><!-- a <b>comment</b> --><p>Text<br/>after a break<hr/>and a rule</p><p>&#160;</p><p> </p>"),
  page("<p>&lt;x&gt; caf&eacute;&nbsp;au&nbsp;lait &unknown; &#x2014; &#8212; &#0; &#xD800; &amp;amp; &alpha;&beta; R&D a&b; &#99999999;</p>"),
  page("<p>1 < 2 and 3 <4 but x<y</p><p>a <!DOCTYPE x> b <?php echo 1 ?> c</p>"),
  page('<p>A picture <img src="a.png" alt="a > b"/> and <img class="inline math" src="b.png"> then <IMG SRC="c.png"></p>'),
  page('<p>Drawn <svg viewBox="0 0 1 1"><svg><text>not words</text></svg><path d=""/></svg> and <svg class="MathJax" /> end</p>'),
  page('<p>Typeset <math><mi>x</mi><mo>=</mo><mn>2</mn></math>, <m:math xmlns:m="u"><m:mi>y</m:mi></m:math> and <mml:math/> <svg:svg><svg:title>t</svg:title></svg:svg>.</p>'),
  page('<script>var a = "<p>no</p>";</script><p>seen</p><style>p { color: red }</style><noscript>not <b>this</b></noscript><template><p>nor this</p></template ><p>end</p><script src="x"/><p>last</p>'),
  page("<p>unclosed <b>bold<p>next</p></div></p> tail <a href='x'>link</a>"),
  page("<P>Upper <EM>case</EM> tags</P><DIV>here</DIV>"),
  page("<p>zero\u200bwidth soft\u00adhyphen em\u2003space line\u2028separator \ufeffbom 日本語 テキスト 👩‍🔬 e\u0301</p>"),
  page('<ul><li>one</li><li>two<ul><li>three</li></ul></li></ul><table><tr><td>a</td><td>b</td></tr></table><blockquote>quote</blockquote>'),
  "<html><body><p>cut in the middle of a <b", "<html><body><p>an open comment <!-- never closed </p></body>", "<html><body><svg><g>never closed</body>", "<body><script>never closed",
];

// Tag soup, the same every time.
let seed = 77;
const rnd = (n) => (seed = (seed * 48271) % 2147483647) % n;
const pieces = ["<p>", "</p>", "<b>", "</b>", "<i class='q'>", "</i>", " ", "  ", "\n", "word", "Two words", "a", "&amp;", "&nbsp;", "&#65;", "<br/>", "<img src='x'/>", "<svg><g/></svg>", "<svg/>",
  "<math><mi>x</mi></math>", "<!-- c -->", "<", ">", "</", "<div>", "</div>", "<span hidden>", "</span>", "<style>", "</style>", "'", "\"", "é", "—"];
for (let k = 0; k < 60; k++) samples.push(`<body>${Array.from({ length: 4 + rnd(40) }, () => pieces[rnd(pieces.length)]).join("")}`);

const file = join(core, "Tests/NPReadingTests/Fixtures/epub-words.json");
writeFileSync(file, `${JSON.stringify(samples.map((xhtml) => ({ xhtml, words: chapterWords(xhtml).words })))}\n`);
console.log(`wrote ${file}: ${samples.length} chapters`);
