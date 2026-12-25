// What the Dart and Swift versions of src/epub-words.js are checked against.
// Every case is also opened in the real page, in three browsers
// (e2e/books.test.mjs), so the reference can't drift from it.
import { chapterTokens } from "../src/epub-words.js";

const doc = (body, bodyTag = "<body>") =>
  `<?xml version="1.0" encoding="utf-8"?>\n<!DOCTYPE html>\n<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Not read</title><style>p > a { color: red }</style></head>${bodyTag}${body}</body></html>`;
const SVG = 'xmlns="http://www.w3.org/2000/svg"';
const MATH = 'xmlns="http://www.w3.org/1998/Math/MathML"';

const CASES = [
  ["plain paragraphs", doc("<h1>Chapter one</h1>\n<p>Two words.</p><p>And\tthen\n three more.</p>")],
  ["entities, spaces that don't break, other scripts", doc("<p>Caf&#233;&#xA0;light &amp; shade&#8201;–&#8201;done</p><p>光子 對 שלום עולם 🙂👍 x\u00a0y\u3000z\ufeffw</p>")],
  ["words broken by markup", doc("<p>un<em>likely</em> events, <b>T</b>he <i>end</i><i>ing</i> is <b> near</b></p><p><span>a</span><!-- not here --><span>b</span> c</p>")],
  ["a line break ends a word", doc("<p>one<br/>two<br />three</p><p>four<img src=\"a.png\" alt=\"\"/>five</p>")],
  ["self-closing tags", doc('<p><a id="p12"/>After an anchor <span/>and <b/>empty tags.</p><p/><div/>end')],
  ["pictures, drawings and equations are one word each", doc(`<p>So <math ${MATH}><semantics><mrow><mi>E</mi><mo>=</mo><mi>m</mi></mrow><annotation encoding="application/x-tex">E=\\frac{m}{1}</annotation></semantics></math> holds, <img class="math_eq" src="eq.png" alt="x"/> too.</p><svg ${SVG} viewBox="0 0 10 10"><text>not words</text><svg ${SVG}><g/></svg></svg><p>after <img src="b.png" alt="nor this"/></p>`)],
  ["prefixed drawings and equations", doc('<p>a <svg:svg xmlns:svg="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><svg:text>no</svg:text></svg:svg> b <m:math xmlns:m="http://www.w3.org/1998/Math/MathML"><m:mi>x</m:mi></m:math> c</p>')],
  ["notes and hidden text count but are quiet", doc('<p>Said so<sup><a href="#n1">3</a></sup> and<a href="#n2"><sup>4</sup></a> again <a epub:type="noteref" href="#n3">note</a> <a role="doc-noteref" href="#n4">5</a>, x<sup>2</sup>.</p><p style="display:none">Hidden words here</p><p hidden="hidden">and here</p><p><span style="color:red; visibility: hidden">gone</span> seen</p>')],
  ["scripts, styles and comments aren't words", doc('<p>one</p><script type="text/javascript">/* < p > no */ var a = "no";</script><style>p { color: red }</style><noscript>no</noscript><!-- <p>no</p> --><?page no?><p>two</p>')],
  ["an attribute with a > in it", doc('<p title="a > b">one <a href="#x" title=\'c > d\'>two</a></p>')],
  ["blocks inside blocks", doc("<div>before<div>inside</div>after<ul><li>first</li><li>second <p>third</p></li></ul></div><table><tr><td>a</td><td>b</td></tr></table>")],
  ["text straight in the body", doc("loose <em>words</em><p>one</p>loose again", '<body class="x" id="b">')],
  ["nothing to read", doc('<div class="cover"/>')],
];

export function buildEpubCases() {
  return CASES.map(([name, xhtml]) => ({ name, xhtml, want: chapterTokens(xhtml) }));
}
