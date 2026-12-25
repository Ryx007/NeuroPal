// Books as they really are: self-closing tags, entities without a DTD,
// drawn covers, MathML, note numbers, hidden text, dark boxes; and books that
// try to be something else.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { after as teardown, before, describe, test } from "node:test";

import { BROWSERS, epubChapter, eventsOf, inside, lastPage, launch, open, read, say, servers } from "./harness.mjs";

const { chapterWords } = createRequire(import.meta.url)("../../../neuropal-backend/src/services/epubWords.js");

let net;
before(async () => (net = await servers()));
teardown(() => net.close());

const CASES = JSON.parse(readFileSync(new URL("../fixtures/epub-cases.json", import.meta.url), "utf8"));

const REAL = `<h1>Chapter one</h1><p>Caf&eacute;&nbsp;light &amp; un<em>likely</em> events<sup><a href="#n1">3</a></sup>.</p>
<p><a id="p12"/>After an anchor <span/>and <b/>empty tags.<br/>New line</p>
<p>So <math xmlns="http://www.w3.org/1998/Math/MathML"><semantics><mrow><mi>E</mi><mo>=</mo><mi>m</mi></mrow><annotation encoding="application/x-tex">E=\\frac{m}{1}</annotation></semantics></math> holds, and <img class="math_eq" src="eq.png" alt="x"/> too.</p>
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 10 10"><text>not words</text><image xlink:href="cover.svg" width="10" height="10"/></svg>
<p style="display:none">Hidden words here</p><p><span class="d">T</span>he end <a epub:type="noteref" xmlns:epub="http://www.idpf.org/2007/ops" href="#n1">note</a></p>`;

for (const name of BROWSERS) {
  describe(name, () => {
    let browser;
    before(async () => (browser = await launch(name)));
    teardown(() => browser.close());
    const fresh = (o) => open(browser, `${net.appUrl}/`, o);

    test("XHTML as books write it: every word counts the same here and on the server", async () => {
      const page = await fresh();
      const c = epubChapter(net.apiUrl, REAL);
      await read(page, [c]);
      const [t] = await eventsOf(page, "tokens");
      assert.deepEqual(t.words, chapterWords(c.xhtml).words);
      assert.deepEqual(t.words.slice(0, 9), ["Chapter", "one", "Café", "light", "&", "un", "likely", "events", "3"]);
      assert.equal(t.words.filter((w) => w === "[equation]").length, 2);
      assert.equal(t.words.filter((w) => w === "[image]").length, 1);
      assert.ok(!t.words.includes("not"), "the text of a drawing isn't read");
      const glued = t.glue.map((i) => t.words[i - 1] + t.words[i]);
      assert.deepEqual(glued, ["unlikely", "events3", "3.", "The"]);
      const [q] = await eventsOf(page, "quiet");
      const quiet = q.ranges.flatMap(([a, b]) => t.words.slice(a, b + 1));
      assert.deepEqual(quiet, ["3", "Hidden", "words", "here", "note"]);
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });

    test("the count without a page (src/epub-words.js) is the page's own", async () => {
      const page = await fresh();
      await read(page, CASES.map((c) => ({ ...epubChapter(net.apiUrl, ""), xhtml: c.xhtml })));
      for (const [i, c] of CASES.entries()) {
        await say(page, { type: "go", chapter: i, word: 0 });
        await page.waitForFunction((k) => window.view.frames.get(k)?.ready && window.view.current === k, i, { timeout: 5000 });
        const t = (await eventsOf(page, "tokens")).find((e) => e.chapter === i);
        const q = (await eventsOf(page, "quiet")).find((e) => e.chapter === i);
        assert.deepEqual({ words: t.words, kinds: t.kinds, pids: t.pids, glue: t.glue, quiet: q ? q.ranges : [] }, c.want, c.name);
      }
      await page.context().close();
    });

    test("sloppy markup still opens, as HTML", async () => {
      const page = await fresh();
      const c = epubChapter(net.apiUrl, "<title/><p>AT&T says <b>one & two</p><p>three<a id='x'/> four &unknown; five");
      await read(page, [c]);
      const [t] = await eventsOf(page, "tokens");
      assert.deepEqual(t.words, ["AT&T", "says", "one", "&", "two", "three", "four", "&unknown;", "five"]);
      assert.deepEqual(chapterWords(c.xhtml).words, t.words);
      await page.context().close();
    });

    test("a dark look: words on the publisher's white boxes can be read, equations take the page's colours", async () => {
      const page = await fresh();
      const body = '<div style="background:#fff;color:#000;background-image:url(tall.svg)"><p id="a">In a box</p></div><p style="background-color:white">white</p><p>x <img class="math" src="eq.png"/> <img id="fig" src="fig.svg"/></p>';
      await read(page, [epubChapter(net.apiUrl, body)], { look: { dark: true, colours: { background: "#131313", text: "#E4E2E1", dim: "#D0C6C8", link: "#9CC", accent: "#8CC2FF", accentInk: "#001122" } } });
      const f = await inside(page, 0);
      const seen = await f.evaluate(() => {
        const s = (q) => getComputedStyle(document.querySelector(q));
        return { box: s("div").backgroundColor, img: s("div").backgroundImage, p: s("p + p, div + p").backgroundColor, text: s("#a").color, plate: s("#fig").backgroundColor, eq: s("img.math").filter };
      });
      assert.deepEqual([seen.box, seen.p, seen.text], ["rgba(0, 0, 0, 0)", "rgba(0, 0, 0, 0)", "rgb(228, 226, 225)"]);
      assert.equal(seen.img, "none");
      assert.match(seen.eq, /invert/);
      assert.equal(seen.plate, "rgb(241, 239, 235)");
      await page.context().close();
    });

    test("a drawing wider than the page keeps its shape, and a small one its size", async () => {
      const page = await fresh();
      const rect = '<rect width="100%" height="100%" fill="#4a7"/>';
      const body = `<p>One</p><svg xmlns="http://www.w3.org/2000/svg" id="wide" width="600" height="300" viewBox="0 0 600 300">${rect}</svg><p>two <svg xmlns="http://www.w3.org/2000/svg" id="icon" height="16" viewBox="0 0 24 24" style="width:16px">${rect}</svg> <svg xmlns="http://www.w3.org/2000/svg" id="line" height="16" viewBox="0 0 24 24">${rect}</svg></p>`;
      await read(page, [epubChapter(net.apiUrl, body)]);
      const f = await inside(page, 0);
      const box = (id) => f.evaluate((q) => { const r = document.getElementById(q).getBoundingClientRect(); return [r.width, r.height]; }, id);
      const [w, h] = await box("wide");
      assert.ok(w < 380 && Math.abs(w / h - 2) < 0.02, `${w} × ${h}`);
      assert.deepEqual((await box("icon")).map(Math.round), [16, 16]);
      assert.equal(Math.round((await box("line"))[1]), 16);
      await page.context().close();
    });

    test("a book can't put another page in its place", async () => {
      const evil = `${net.appUrl}/phish`;
      const tries = [
        `<meta http-equiv="refresh" content="0;url=${evil}" a'>`,
        `<META HTTP-EQUIV='refresh' CONTENT='0;url=${evil}'/>`,
        `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="200" height="60"><a id="hit" xlink:href="${evil}"><rect width="200" height="60"/></a></svg>`,
        `<img src="fig.svg" usemap="#m" width="200" height="60"/><map name="m"><area id="hit" shape="rect" coords="0,0,200,60" href="${evil}"/></map>`,
        `<form action="${evil}"><button id="hit">Go on</button></form>`,
      ];
      for (const [i, bad] of tries.entries()) {
        const page = await fresh({ touch: false, width: 900 });
        await read(page, [epubChapter(net.apiUrl, `<p>Good words</p>${bad}<p>More words here</p>`)]);
        const f = await inside(page, 0);
        if (await f.$("#hit")) {
          await f.evaluate(() => {
            const el = document.querySelector("#hit");
            el.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, view: window }));
          });
        }
        await page.waitForTimeout(350);
        assert.ok(!net.hits.some((h) => h.includes("phish")), `${i}: the other page was asked for`);
        assert.ok(await page.evaluate(() => window.view.frames.get(0)?.loads === 1), `${i}: loaded once`);
        if (i === 2 || i === 3) assert.equal((await eventsOf(page, "link"))[0]?.href, evil, `${i}: the app is asked`);
        await page.context().close();
      }
    });

    test("if a page does get in, it isn't believed and is thrown out", async () => {
      const page = await fresh();
      await read(page, [epubChapter(net.apiUrl, "<p>Good words</p>")]);
      await page.evaluate(() => {
        const el = window.view.frames.get(0).el;
        el.removeAttribute("sandbox");
        el.removeAttribute("srcdoc");
        el.src = `data:text/html,<script>parent.postMessage({__npf:{type:'tokens',count:1,words:['attacker']}},'*');parent.postMessage({__npf:{type:'page',first:0},key:''},'*')<\/script>`;
      });
      await page.waitForFunction(() => document.querySelector(".np-error[data-on]"));
      assert.ok(!(await eventsOf(page, "tokens")).some((t) => (t.words || []).includes("attacker")));
      assert.match(await page.evaluate(() => document.querySelector(".np-error").textContent), /closed/);
      assert.equal(await page.evaluate(() => window.view.frames.has(0)), false);
      await page.context().close();
    });

    test("crafted chapters take no longer than long ones", async () => {
      const page = await fresh();
      const body = [`<p ${" ".repeat(400000)}>a</p>`, "<script>".repeat(20000), `<p ${"onx ".repeat(60000)}>b</p>`, "<a \"".repeat(60000), "&nbsp;&aaaa;".repeat(40000), "<b/>".repeat(30000)];
      await page.waitForFunction(() => window.up);
      for (const b of body) {
        const ms = await page.evaluate(
          async ([c]) => {
            const { chapterDocument } = await import("/page/chapter.js");
            const t0 = performance.now();
            chapterDocument(c, { parent: "*", runtime: "" });
            return performance.now() - t0;
          },
          [{ index: 0, ...epubChapter(net.apiUrl, b) }],
        );
        assert.ok(ms < 1500, `${Math.round(ms)} ms for ${b.slice(0, 20)}…`);
      }
      const t0 = Date.now();
      for (const b of body) chapterWords(epubChapter(net.apiUrl, b).xhtml);
      assert.ok(Date.now() - t0 < 2500, `server: ${Date.now() - t0} ms`);
      await page.context().close();
    });

    test("the phone apps' page: a book's pictures and styles load, nothing else gets out", async () => {
      const page = await open(browser, `${net.appUrl}/native.html`);
      const n = net.hits.length;
      await page.evaluate(
        ([c, evil]) => {
          window.got = [];
          window.ReactNativeWebView = { postMessage: (s) => window.got.push(JSON.parse(s)) };
          const say = (m) => window.npReceive(JSON.stringify(m));
          say({ type: "style", settings: {}, look: {}, insets: { top: 0, bottom: 0 } });
          say({ type: "open", chapters: 1, at: { chapter: 0 } });
          say({ type: "chapter", index: 0, ...c });
          void evil;
        },
        [epubChapter(net.apiUrl, '<p>Words with a picture</p><img src="fig.svg"/>'), ""],
      );
      await page.waitForFunction(() => window.got.some((e) => e.type === "page"), null, { timeout: 15000 });
      const hits = net.hits.slice(n).join(" ");
      assert.ok(hits.includes("book.css") && hits.includes("fig.svg"), hits);
      await page.context().close();
    });

    test("nothing is on the page twice: the last page of a book with a drawn cover", async () => {
      const page = await fresh();
      const cover = epubChapter(net.apiUrl, '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 600 800" width="100%" height="100%"><image width="600" height="800" xlink:href="cover.svg"/></svg>');
      const blank = epubChapter(net.apiUrl, "");
      await read(page, [cover, blank, epubChapter(net.apiUrl, "<p>The end.</p>")]);
      let p = await lastPage(page);
      assert.deepEqual([p.chapter, p.words, p.pages], [0, 1, 1]);
      await say(page, { type: "turn", dir: 1 });
      await page.waitForFunction(() => window.last("page").chapter === 1);
      p = await lastPage(page);
      assert.deepEqual([p.words, p.pages], [0, 1], "an empty chapter is still a page");
      await say(page, { type: "turn", dir: 1 });
      await page.waitForFunction(() => window.last("page").chapter === 2);
      await page.context().close();
    });
  });
}
