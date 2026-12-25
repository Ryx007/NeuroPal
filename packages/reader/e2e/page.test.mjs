// The reading page in Chrome (Android's web view), WebKit (iOS) and Firefox.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { after as teardown, before, describe, test } from "node:test";

import { BROWSERS, after, epubChapter, eventsOf, inside, lastPage, launch, open, paragraph, read, say, sentence, servers, textChapter } from "./harness.mjs";

let net;
before(async () => (net = await servers()));
teardown(() => net.close());

// Every word of a chapter: which screen it is on and whether it is cut off.
const survey = (frame, box) =>
  frame.evaluate(({ top, bottom }) => {
    const out = { cut: [], count: 0 };
    const w = innerWidth;
    const h = innerHeight;
    const x0 = scrollX;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let n;
    while ((n = walker.nextNode())) {
      if (!n.nodeValue.trim() || n.parentElement.closest("[data-np-ui], script, style")) continue;
      const re = /\S+/g;
      let m;
      while ((m = re.exec(n.nodeValue))) {
        const r = document.createRange();
        r.setStart(n, m.index);
        r.setEnd(n, m.index + m[0].length);
        for (const b of r.getClientRects()) {
          const x = (((b.left + x0) % w) + w) % w;
          if (x < 2 || x + b.width > w - 1 || b.top < top - 8 || b.bottom > h - bottom + 8) out.cut.push([m[0], Math.round(x), Math.round(b.top), Math.round(b.width)]);
        }
        out.count += 1;
      }
    }
    return out;
  }, box);

for (const name of BROWSERS) {
  describe(name, () => {
    let browser;
    before(async () => (browser = await launch(name)));
    teardown(() => browser.close());
    const fresh = (o) => open(browser, `${net.appUrl}/`, o);

    test("a heading never stands alone at the foot of a page", async () => {
      const book = Array.from({ length: 50 }, (_, i) => `<h2>${sentence(2 + (i % 7))}</h2>${i % 5 === 4 ? `<h3>${sentence(3)}</h3>` : ""}${Array.from({ length: 1 + (i % 3) }, () => `<p>${paragraph()}</p>`).join("")}`).join("");
      for (const chapter of [epubChapter(net.apiUrl, book), textChapter(200)]) {
        const page = await fresh();
        await read(page, [chapter]);
        const alone = await (await inside(page, 0)).evaluate(() => {
          const lines = (el) => {
            const r = document.createRange();
            r.selectNodeContents(el);
            return [...r.getClientRects()].filter((b) => b.width > 1);
          };
          // What follows is on another page when it starts further up.
          return [...document.querySelectorAll("h2, h3")].filter((h) => h.nextElementSibling && lines(h.nextElementSibling)[0].top < lines(h).at(-1).top).map((h) => h.textContent);
        });
        assert.deepEqual(alone, [], chapter.kind);
        await page.context().close();
      }
    });

    test("no word lies loose beside a block: WebKit on iOS wouldn't colour it", async () => {
      const page = await fresh();
      const body = "<h2>Two <em>kinds</em> of pairs</h2><p>Plain <b>words</b> here.</p><ul><li>Outer item<ul><li>Inner one</li><li><p>Inner two</p> and more</li></ul></li></ul><table><tr><td>Cell<div>box</div></td></tr></table>";
      await read(page, [epubChapter(net.apiUrl, body)]);
      const [tokens] = await eventsOf(page, "tokens");
      assert.equal(tokens.words.join(" "), "Two kinds of pairs Plain words here. Outer item Inner one Inner two and more Cell box");
      const loose = await (await inside(page, 0)).evaluate(() => {
        const out = [];
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        for (let n = walker.nextNode(); n; n = walker.nextNode()) {
          const el = n.parentElement;
          const block = (e) => getComputedStyle(e).display !== "inline";
          if (n.nodeValue.trim() && !el.closest("[data-np-ui]") && ([...el.children].some(block) || /^H\d$/i.test(el.tagName))) out.push(n.nodeValue);
        }
        return out;
      });
      assert.deepEqual(loose, []);
      await page.context().close();
    });

    test("the reading type is there from the first layout, whatever changes meanwhile", async () => {
      const page = await fresh();
      const css = readFileSync(new URL("../assets/font-dyslexic.css", import.meta.url), "utf8");
      const look = { fontFamily: '"NP OpenDyslexic", sans-serif' };
      await page.evaluate((css) => {
        const send = PageView.prototype.receive;
        PageView.prototype.receive = function (m) {
          // Another style right behind the first, as when a bar opens.
          send.call(this, m.type === "style" ? { ...m, fontCss: css } : m);
          if (m.type === "chapter") for (let i = 1; i < 6; i++) send.call(this, { type: "style", insets: { top: 44, bottom: 48 + i } });
        };
      }, css);
      await read(page, [epubChapter(net.apiUrl, "<p>nonlinear crystal, which emits photon pairs</p>")], { look });
      const f = await inside(page, 0);
      await f.waitForFunction(() => document.fonts.status === "loaded");
      const got = await f.evaluate(() => {
        const width = (family) => {
          const s = document.createElement("span");
          s.setAttribute("style", `position:absolute;white-space:nowrap;font-family:${family} !important`);
          s.textContent = "nonlinear crystal";
          document.body.append(s);
          const w = s.getBoundingClientRect().width;
          s.remove();
          return w;
        };
        return { own: width('"NP OpenDyslexic", monospace'), mono: width("monospace"), faces: [...document.fonts].map((x) => x.status) };
      });
      assert.ok(got.faces.length > 0 && got.faces.every((s) => s === "loaded"), got.faces.join());
      assert.ok(Math.abs(got.own - got.mono) > 5, JSON.stringify(got));
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });

    test("a text chapter fills screens, and no word is cut", async () => {
      const page = await fresh();
      await read(page, [textChapter(40, "On light"), textChapter(3)]);
      const p = await lastPage(page);
      assert.equal(p.page, 0);
      assert.equal(p.first, 0);
      assert.ok(p.pages > 8, `${p.pages} screens`);
      const f = await inside(page, 0);
      const s = await survey(f, { top: 44, bottom: 48 });
      assert.deepEqual(s.cut.slice(0, 5), []);
      const [tokens] = await eventsOf(page, "tokens");
      assert.equal(tokens.count, p.words);
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });

    test("turning forward shows every word once, into the next chapter; back returns the same way", async () => {
      const page = await fresh();
      await read(page, [textChapter(14, "One"), textChapter(2, "Two"), textChapter(6, "Three")]);
      const seen = [await lastPage(page)];
      for (let i = 0; i < 60; i++) {
        const now = seen.at(-1);
        if (now.chapter === 2 && now.atEnd) break;
        seen.push(await after(page, () => say(page, { type: "turn", dir: 1 }), (e) => e.chapter !== now.chapter || e.page === now.page + 1));
        await page.waitForTimeout(330);
      }
      for (let i = 1; i < seen.length; i++) {
        const [a, b] = [seen[i - 1], seen[i]];
        if (a.chapter === b.chapter) assert.equal(b.first, a.last + 1, `screen ${i}`);
        else assert.deepEqual([a.atEnd, b.first, b.page, b.chapter], [true, 0, 0, a.chapter + 1]);
      }
      assert.equal(seen.at(-1).last, seen.at(-1).words - 1);
      await say(page, { type: "turn", dir: 1 });
      await page.waitForTimeout(300);
      assert.deepEqual((await eventsOf(page, "bounds")).map((b) => b.dir), [1]);
      for (let i = seen.length - 2; i >= 0; i--) {
        const want = seen[i];
        const got = await after(page, () => say(page, { type: "turn", dir: -1 }), (e) => e.chapter === want.chapter && e.page === want.page);
        assert.deepEqual([got.first, got.last], [want.first, want.last]);
        await page.waitForTimeout(330);
      }
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });

    test("changing the type size or the window keeps the place, and coming back is exact", async () => {
      const page = await fresh();
      await read(page, [textChapter(40)], { at: { chapter: 0, word: 900 } });
      const start = await lastPage(page);
      assert.ok(start.first <= 900 && start.last >= 900);
      for (const size of [28, 34, 16, 22]) {
        const e = await after(page, () => say(page, { type: "style", settings: { size } }), (x) => x.reason === "layout");
        assert.ok(e.first <= 900 && e.last >= 900, `${size}: ${e.first}-${e.last}`);
      }
      const back = await after(page, () => say(page, { type: "style", settings: { size: 20 } }), (x) => x.reason === "layout");
      assert.deepEqual([back.first, back.last], [start.first, start.last]);
      const wide = await after(page, () => page.setViewportSize({ width: 1180, height: 780 }), (x) => x.reason === "layout");
      assert.ok(wide.first <= 900 && wide.last >= 900);
      const f = await inside(page, 0);
      assert.equal(await f.evaluate(() => getComputedStyle(document.body).columnCount), "2");
      await page.context().close();
    });

    test("a word far down its page stays in view when the text is laid out again", async () => {
      const page = await fresh();
      const chapter = textChapter(40);
      await read(page, [chapter]);
      const second = await after(page, () => say(page, { type: "turn", dir: 1 }), (e) => e.page === 1);
      const low = second.last - 3; // near the bottom of the second page
      await page.context().close();
      const again = await fresh();
      await read(again, [chapter], { at: { chapter: 0, word: low } });
      const seen = (e, what) => assert.ok(e.first <= low && e.last >= low, `${what}: ${low} is not in ${e.first}-${e.last}`);
      seen(await lastPage(again), "opened");
      for (const [what, message] of [
        ["bars", { type: "style", insets: { top: 90, bottom: 120 } }],
        ["larger", { type: "style", settings: { size: 27 } }],
        ["smaller", { type: "style", settings: { size: 15 } }],
      ]) {
        seen(await after(again, () => say(again, message), (e) => e.reason === "layout"), what);
      }
      // After a turn it is the page's first word that counts.
      const turned = await after(again, () => say(again, { type: "turn", dir: 1 }), (e) => e.reason !== "layout");
      const e = await after(again, () => say(again, { type: "style", settings: { size: 24 } }), (x) => x.reason === "layout");
      assert.ok(e.first <= turned.first && e.last >= turned.first);
      await again.context().close();
    });

    test("two columns: words run on from screen to screen", async () => {
      const page = await fresh({ width: 1280, height: 800, touch: false });
      await read(page, [textChapter(30)]);
      let prev = await lastPage(page);
      for (let i = 0; i < 4; i++) {
        const next = await after(page, () => say(page, { type: "turn", dir: 1 }), (e) => e.page === prev.page + 1);
        assert.equal(next.first, prev.last + 1);
        prev = next;
        await page.waitForTimeout(300);
      }
      await page.context().close();
    });

    test("an EPUB chapter: the book's styles, pictures that load late, no word cut", async () => {
      const page = await fresh();
      const body = `<h1>Chapter one</h1><p>${paragraph()}</p><p><img src="tall.svg" alt="A tall figure"/></p>${Array.from({ length: 25 }, () => `<p>${paragraph()}</p>`).join("")}<table><tr><td>one</td><td>two</td></tr></table><p id="end">The <em>very</em> last words.</p>`;
      await read(page, [epubChapter(net.apiUrl, body)]);
      const [t] = await eventsOf(page, "tokens");
      assert.equal(t.words[0], "Chapter");
      assert.equal(t.kinds.filter((k) => k === "img").length, 1);
      assert.equal(t.words.length, t.pids.length);
      await page.waitForTimeout(700);
      const f = await inside(page, 0);
      assert.deepEqual((await survey(f, { top: 44, bottom: 48 })).cut.slice(0, 5), []);
      const img = await f.evaluate(() => {
        const b = document.querySelector("img").getBoundingClientRect();
        return [b.width, b.height];
      });
      assert.ok(img[0] <= 390 && img[1] <= 780 - 92 + 1 && img[1] > 300, `picture ${img}`);
      const end = await after(page, () => say(page, { type: "go", chapter: 0, anchor: "end" }));
      assert.ok(end.last === t.words.length - 1 && end.atEnd);
      await page.context().close();
    });

    test("a table wider than the page is made to fit; nothing lies over the next page", async () => {
      const page = await fresh();
      const table = (id, n, cell) => `<table id="${id}">${`<tr>${Array.from({ length: n }, (_, i) => `<td>${cell(i)}</td>`).join("")}</tr>`.repeat(3)}</table>`;
      const body = [
        table("few", 3, (i) => `cell ${i}`),
        table("numbers", 6, (i) => `0.${i}2345`),
        `<table id="long">${`<tr><td>${sentence(9)}</td><td>${sentence(6)}</td></tr>`.repeat(30)}</table>`,
        table("words", 7, () => `<span style="white-space:nowrap">interferometer spectroscopy</span>`),
        table("formulas", 3, () => `<math xmlns="http://www.w3.org/1998/Math/MathML"><mtext>nothing here breaks</mtext></math>`),
        table("pictures", 4, () => `<img src="wide.svg" width="600" height="100" alt=""/>`),
        `<p>${paragraph()}</p>`,
      ].join("");
      await read(page, [epubChapter(net.apiUrl, body)]);
      await page.waitForTimeout(500);
      const f = await inside(page, 0);
      const measure = () =>
        f.evaluate(() =>
          Object.fromEntries(
            [...document.querySelectorAll("table")].map((t) => {
              const width = Math.max(...[...t.getClientRects()].map((r) => r.width)); // of the piece on one page
              return [t.id, { fits: width <= t.parentElement.clientWidth + 1, breaks: t.hasAttribute("data-np-tight"), size: parseFloat(getComputedStyle(t).fontSize) / parseFloat(getComputedStyle(document.querySelector("p")).fontSize) }];
            }),
          ),
        );
      const got = await measure();
      assert.deepEqual(Object.keys(got).filter((id) => !got[id].fits), []);
      for (const id of ["few", "long"]) assert.deepEqual([got[id].size, got[id].breaks], [1, false], `${id} fits as it is, also over several pages`);
      assert.ok(got.numbers.size < 1 && got.numbers.size >= 0.7, `numbers: ${got.numbers.size}`);
      assert.equal(got.words.breaks, true);
      const { pages } = await lastPage(page);
      assert.ok(Math.abs((await f.evaluate(() => document.scrollingElement.scrollWidth)) - pages * 390) < 30, "no page beyond the words");
      // Larger type: made to fit anew, however wide the machine's letters are.
      for (const size of [30, 44]) {
        await say(page, { type: "style", settings: { size } });
        await page.waitForTimeout(400);
        const now = await measure();
        assert.deepEqual(Object.keys(now).filter((id) => !now[id].fits), [], `at ${size}: ${JSON.stringify(now)}`);
      }
      await page.context().close();
    });

    test("alignment: the reader's choice replaces the book's, except where a line is centred", async () => {
      const page = await fresh({ touch: false });
      const body = `<p id="j">${paragraph()}</p><p id="c" class="c">A centred line</p><h1 id="h">Title</h1>`;
      const aligned = async (align) => {
        const f = await inside(page, 0);
        await say(page, { type: "style", settings: { align } });
        await page.waitForTimeout(60);
        return f.evaluate(() => ["j", "c", "h"].map((id) => getComputedStyle(document.getElementById(id)).textAlign));
      };
      await read(page, [epubChapter(net.apiUrl, body)]);
      assert.deepEqual(await aligned("left"), ["start", "center", "center"]);
      assert.deepEqual(await aligned("justify"), ["justify", "center", "center"]);
      await page.context().close();
    });

    test("a right-to-left book turns the other way", async () => {
      const page = await fresh();
      const line = "ضوء الفوتون يمر عبر البلورة ثم يصل إلى الكاشف في زمن قصير جدا ";
      await read(page, [epubChapter(net.apiUrl, Array.from({ length: 30 }, () => `<p>${line.repeat(4)}</p>`).join(""), "rtl")]);
      const a = await lastPage(page);
      const b = await after(page, () => say(page, { type: "turn", dir: 1 }), (e) => e.page === 1);
      assert.equal(b.first, a.last + 1);
      const f = await inside(page, 0);
      await page.waitForTimeout(350);
      const box = await f.evaluate(() => scrollX);
      assert.ok(box < 0, `scrolled to ${box}`);
      await page.context().close();
    });

    test("a book can't run code or call home", async () => {
      const page = await fresh();
      net.hits.length = 0;
      const evil = `<script>parent.postMessage({__npf:{type:'tap',word:1}},'*');window.pwned=1</script>
        <img src="x.png" onerror="window.pwned=2"/><a id="a" href="javascript:window.pwned=3">x</a>
        <img src="${net.appUrl}/beacon.png"/><svg onload="window.pwned=4"></svg><iframe src="${net.appUrl}/frame"></iframe>
        <form action="${net.appUrl}/form"><input/></form><link rel="stylesheet" href="${net.appUrl}/evil.css"/>
        <style>body{background:url(${net.appUrl}/bg.png)}</style><meta http-equiv="refresh" content="0;url=${net.appUrl}/gone"/>
        <base href="${net.appUrl}/"/><p>${sentence(12)}</p>`;
      await read(page, [epubChapter(net.apiUrl, evil)]);
      await page.waitForTimeout(400);
      const f = await inside(page, 0);
      assert.equal(await f.evaluate(() => window.pwned), undefined);
      await f.evaluate(() => document.getElementById("a").click());
      await page.waitForTimeout(100);
      assert.equal(await f.evaluate(() => window.pwned), undefined);
      assert.deepEqual(net.hits.filter((h) => h.startsWith("app")), []);
      assert.equal((await eventsOf(page, "tap")).length, 0);
      assert.equal(await f.evaluate(() => { try { return String(parent.document.title); } catch { return "blocked"; } }), "blocked");
      await page.context().close();
    });

    test("a book whose names hide the document's own opens like any other", async () => {
      const page = await fresh();
      const errors = [];
      page.on("pageerror", (e) => errors.push(String(e)));
      const names = ["body", "head", "fonts", "documentElement", "createElement", "createRange", "createTreeWalker", "querySelector", "addEventListener", "getElementsByTagName", "importNode"];
      const body = `${names.map((n, i) => (i % 2 ? `<form name="${n}"></form>` : `<img name="${n}" src="x.png" alt=""/>`)).join("")}<p>${sentence(12)}</p><p><a name="here">A place</a> ${sentence(5)}</p>`;
      await read(page, [epubChapter(net.apiUrl, body)]);
      await page.waitForTimeout(300);
      const [t] = await eventsOf(page, "tokens");
      assert.equal(t.count, 19 + 6); // (a picture is a word, too)
      assert.ok(await (await inside(page, 0)).evaluate(() => Boolean(document.querySelector('a[name="here"]')) && getComputedStyle(document.body).display === "block"));
      assert.deepEqual(errors, []);
      await page.context().close();
    });

    test("links: inside the chapter they move there, others are handed to the app", async () => {
      const page = await fresh({ touch: false });
      const body = `<p><a id="in" href="#note">1</a> <a id="next" href="two.xhtml#x">next</a> <a id="web" href="https://example.org/a">web</a></p>${Array.from({ length: 20 }, () => `<p>${paragraph()}</p>`).join("")}<p id="note">The note itself.</p>`;
      await read(page, [epubChapter(net.apiUrl, body)]);
      const f = await inside(page, 0);
      const e = await after(page, () => f.click("#in"), (x) => x.reason === "link");
      assert.ok(e.atEnd);
      assert.equal((await eventsOf(page, "jump"))[0].first, 0);
      await after(page, () => say(page, { type: "go", chapter: 0, word: 0 }));
      await f.click("#next");
      await f.click("#web");
      await page.waitForTimeout(100);
      assert.deepEqual((await eventsOf(page, "link")).map((l) => [l.href.replace(net.apiUrl, ""), l.external]), [["/documents/1/epub/ticket/OEBPS/two.xhtml#x", false], ["https://example.org/a", true]]);
      assert.equal(page.url(), `${net.appUrl}/`);
      // (the middle button would open a tab of its own)
      await f.click("#web", { button: "middle" });
      await page.waitForTimeout(200);
      assert.equal((await eventsOf(page, "link")).length, 3);
      assert.equal(page.context().pages().length, 1);
      await page.context().close();
    });

    test("the voice: the word is marked, the page turns with it, and stays put when told", async () => {
      const page = await fresh();
      await read(page, [textChapter(20), textChapter(4)]);
      const first = await lastPage(page);
      const f = await inside(page, 0);
      const marked = (n) => f.evaluate((n) => [...(CSS.highlights.get(n) || [])].map((r) => r.toString()).join("|"), n);
      await say(page, { type: "speak", chapter: 0, word: 3, sentence: [0, 8], playing: true, follow: true });
      await page.waitForTimeout(80);
      assert.ok((await marked("np-word")).length > 0);
      assert.equal((await marked("np-word")).split(" ").length, 1);
      const e = await after(page, () => say(page, { type: "speak", chapter: 0, word: first.last + 1, playing: true, follow: true }));
      assert.deepEqual([e.page, e.reason], [1, "voice"]);
      await page.waitForTimeout(320);
      await say(page, { type: "speak", chapter: 0, word: 2, playing: true, follow: false });
      await page.waitForTimeout(250);
      assert.equal((await lastPage(page)).page, 1);
      const c = await after(page, () => say(page, { type: "speak", chapter: 1, word: 5, playing: true, follow: true }), (x) => x.chapter === 1);
      assert.equal(c.reason, "voice");
      await say(page, { type: "hush" });
      await page.waitForTimeout(80);
      assert.equal(await marked("np-word"), "");
      await page.context().close();
    });

    test("highlights are drawn on the right words, with their notes", async () => {
      const page = await fresh({ touch: false });
      await read(page, [epubChapter(net.apiUrl, `<p>alpha beta <b>gamma</b> delta epsilon zeta eta theta</p>${Array.from({ length: 9 }, () => `<p>${paragraph()}</p>`).join("")}`)]);
      await say(page, { type: "marks", items: [{ id: "m1", chapter: 0, start: 1, end: 3, color: "yellow", note: true }, { id: "m2", chapter: 0, start: 6, end: 6, color: "pink" }] });
      await page.waitForTimeout(80);
      const f = await inside(page, 0);
      assert.deepEqual(await f.evaluate(() => ["yellow", "pink", "blue"].map((c) => [...(CSS.highlights.get(`np-${c}`) || [])].map((r) => r.toString()))), [["beta gamma delta"], ["eta"], []]);
      assert.equal(await f.locator(".np-note").count(), 1);
      const b = await f.locator("b").boundingBox();
      await page.mouse.click(b.x + b.width / 2, b.y + b.height / 2);
      await page.waitForTimeout(80);
      assert.equal((await eventsOf(page, "mark"))[0].id, "m1");
      await page.context().close();
    });

    test("selecting with a mouse gives whole words", async () => {
      const page = await fresh({ touch: false });
      await read(page, [epubChapter(net.apiUrl, `<p style="text-indent:0">alpha beta <b id="g">gamma</b> delta epsilon</p><p id="two" style="text-indent:0">second paragraph here</p>`)]);
      const f = await inside(page, 0);
      const g = await f.locator("#g").boundingBox();
      const t = await f.locator("#two").boundingBox();
      await page.mouse.move(g.x + 4, g.y + g.height / 2);
      await page.mouse.down();
      await page.mouse.move(t.x + 60, t.y + t.height / 2, { steps: 5 });
      await page.mouse.up();
      await page.waitForTimeout(400);
      const s = (await eventsOf(page, "select")).filter((e) => e.done).at(-1);
      assert.equal(s.start, 2);
      assert.ok(s.text.startsWith("gamma delta epsilon\n\nsecond"), JSON.stringify(s.text));
      assert.ok(s.box.top < s.box.bottom);
      await page.context().close();
    });

    test("scroll layout: one long page, the place kept, the end leads on", async () => {
      const page = await fresh();
      await read(page, [textChapter(16), textChapter(4)], { settings: { layout: "scroll" }, at: { chapter: 0, word: 400 } });
      const p = await lastPage(page);
      assert.ok(Math.abs(p.first - 400) < 40, `${p.first}`);
      const f = await inside(page, 0);
      await f.evaluate(() => scrollTo(0, 1e6));
      await page.waitForTimeout(300);
      const end = await lastPage(page);
      assert.equal(end.atEnd, true);
      assert.equal(end.last, end.words - 1);
      const n = await after(page, () => say(page, { type: "turn", dir: 1 }), (e) => e.chapter === 1);
      assert.equal(n.first, 0);
      await page.context().close();
    });

    test("skim mode: the page becomes a card; a click on it leaves", async () => {
      const page = await fresh({ touch: false });
      await read(page, [textChapter(20)]);
      await say(page, { type: "skim", on: true, top: 60, bottom: 160 });
      await page.waitForTimeout(350);
      const card = await page.locator(".np-card").boundingBox();
      assert.ok(card.width < 320 && card.y >= 59 && card.y + card.height <= 621, JSON.stringify(card));
      const e = await after(page, () => say(page, { type: "turn", dir: 1 }), (x) => x.page === 1);
      assert.equal(e.reason, "turn");
      await page.mouse.click(195, 300);
      await page.waitForTimeout(100);
      assert.equal((await eventsOf(page, "leaveSkim")).length, 1);
      await page.context().close();
    });

    test("KaTeX may arrive at any moment, also while the first chapter is still loading", async () => {
      for (const wait of [0, 1, 25, 700]) {
        const page = await fresh();
        await page.waitForFunction(() => window.up);
        const one = { kind: "text", title: "One", blocks: [{ kind: "text", text: paragraph() }, { kind: "math", tex: "E=mc^2", show: "E = mc²" }, { kind: "text", text: paragraph() }] };
        await page.evaluate(
          ({ chapters, wait }) => {
            window.chapters = chapters;
            window.mount();
            const kit = () => window.view.mathKit({ css: ".k{color:red}", renderMath: (tex) => `<span class="k">${tex}</span>` });
            const push = window.events.push;
            window.events.push = function (e) {
              if (e.type === "needMath") wait ? setTimeout(kit, wait) : kit();
              return push.call(this, e);
            };
            window.view.receive({ type: "style", settings: {}, look: { colours: {} } });
            window.view.receive({ type: "open", chapters: chapters.length, at: { chapter: 0 } });
          },
          { chapters: [one, one, textChapter(3)], wait },
        );
        await page.waitForFunction(() => window.last("page"), null, { timeout: 5000 });
        await page.waitForTimeout(wait + 500);
        assert.equal((await lastPage(page)).chapter, 0);
        const f = await inside(page, 0);
        assert.equal(await f.locator(".k").count(), 1, `after ${wait} ms`);
        // One frame for each chapter, the neighbour drawn again too.
        const [shown, known] = await page.evaluate(() => [document.querySelectorAll("iframe").length, window.view.frames.size]);
        assert.equal(shown, known);
        assert.equal(await (await inside(page, 1)).locator(".k").count(), 1);
        await page.context().close();
      }
    });

    test("a chapter that can't be loaded says so and tries again", async () => {
      const page = await fresh({ touch: false });
      await page.waitForFunction(() => window.up);
      await page.evaluate(() => {
        window.mount();
        window.view.receive({ type: "style", settings: {}, look: { colours: {} } });
        window.view.receive({ type: "open", chapters: 2, at: { chapter: 0 } });
        window.view.receive({ type: "chapterError", index: 0, message: "You’re offline." });
      });
      await page.getByText("You’re offline.").waitFor();
      await page.evaluate((c) => (window.chapters = [c, c]), textChapter(5));
      await page.getByRole("button", { name: "Try again" }).click();
      assert.equal((await eventsOf(page, "retry"))[0].chapter, 0);
      await page.evaluate(() => window.view.receive({ type: "chapter", index: 0, ...window.chapters[0] }));
      await page.waitForFunction(() => window.last("page"));
      assert.equal(await page.getByText("You’re offline.").isVisible(), false);
      await page.context().close();
    });

    test("the phone apps' page speaks JSON", async () => {
      const page = await open(browser, `${net.appUrl}/native.html`);
      const c = [textChapter(8), textChapter(2)];
      await page.evaluate((c) => {
        window.got = [];
        window.npListener = (s) => {
          const e = JSON.parse(s);
          window.got.push(e);
          if (e.type === "need") window.npReceive(JSON.stringify({ type: "chapter", index: e.chapter, ...c[e.chapter] }));
        };
        window.npReceive(JSON.stringify([{ type: "style", settings: {}, look: { colours: { background: "#FFFFFF", text: "#111111" } } }, { type: "open", chapters: 2, at: { chapter: 0 } }]));
      }, c);
      await page.waitForFunction(() => window.got.some((e) => e.type === "page"));
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });
  });
}
