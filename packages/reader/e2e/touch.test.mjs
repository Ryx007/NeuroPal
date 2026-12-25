// Fingers on the page, equations, the ruler, and how long things take.
import assert from "node:assert/strict";
import { after as teardown, before, describe, test } from "node:test";

import { BROWSERS, COLOURS, after, epubChapter, eventsOf, finger, inside, lastPage, launch, line, open, paragraph, read, say, sentence, servers, textChapter } from "./harness.mjs";

let net;
before(async () => (net = await servers()));
teardown(() => net.close());

for (const name of BROWSERS) {
  describe(name, () => {
    let browser;
    before(async () => (browser = await launch(name)));
    teardown(() => browser.close());
    const fresh = (o) => open(browser, `${net.appUrl}/`, o);
    const W = 390;
    /** A point on a word of the first paragraph, wherever this browser puts it. */
    const onAWord = (f) =>
      f.evaluate(() => {
        const r = document.createRange();
        const words = document.querySelector("p").firstChild;
        r.setStart(words, 16);
        r.setEnd(words, 24);
        const b = r.getClientRects()[0];
        return [b.left + b.width / 2, b.top + b.height / 2];
      });

    test("taps: the edges turn, the corner bookmarks, the middle calls the controls", async () => {
      const page = await fresh();
      await read(page, [textChapter(20), textChapter(3)]);
      const f = await inside(page, 0);
      const e = await after(page, () => finger(f, [[W - 20, 500]]), (x) => x.page === 1);
      assert.equal(e.reason, "turn");
      await page.waitForTimeout(330);
      await after(page, () => finger(f, [[20, 500]]), (x) => x.page === 0);
      await page.waitForTimeout(330);
      await finger(f, [[W - 14, 20]]);
      await finger(f, [[W / 2, 300]]);
      assert.equal((await eventsOf(page, "corner")).length, 1);
      const [tap] = await eventsOf(page, "tap");
      assert.equal(typeof tap.word, "number");
      assert.equal((await lastPage(page)).page, 0);
      await page.context().close();
    });

    test("while the voice is open: one tap calls the controls, two on a word send the voice there", async () => {
      const page = await fresh();
      await read(page, [textChapter(20), textChapter(3)]);
      const f = await inside(page, 0);
      const [x, y] = await onAWord(f);
      const twice = async () => {
        await finger(f, [[x, y]]);
        await page.waitForTimeout(90);
        await finger(f, [[x + 4, y + 3]]);
        await page.waitForTimeout(400);
      };
      await twice();
      const plain = await eventsOf(page, "tap");
      assert.deepEqual(plain.map((e) => Boolean(e.double)), [false, false], "no voice: two taps are two taps, at once");
      const word = plain[0].word;
      assert.ok(word >= 0);
      await say(page, { type: "speak", chapter: 0, word: 0, playing: true, follow: false });
      await twice();
      assert.deepEqual((await eventsOf(page, "tap")).slice(2).map((e) => [e.word, Boolean(e.double)]), [[word, true]]);
      await finger(f, [[x, y]]);
      await page.waitForTimeout(420);
      assert.deepEqual((await eventsOf(page, "tap")).slice(3).map((e) => [e.word, Boolean(e.double)]), [[word, false]], "one tap stays one tap");
      await say(page, { type: "hush" });
      await finger(f, [[x, y]]);
      await page.waitForTimeout(60);
      assert.equal((await eventsOf(page, "tap")).length, 5, "and without the voice nothing waits");
      await page.context().close();
    });

    test("the click a browser sends after a tap is not a second tap, whichever chapter it lands in", async () => {
      const page = await fresh();
      await read(page, [textChapter(5), textChapter(6)]);
      const f = await inside(page, 0);
      const send = (type, pointerType) => f.evaluate(([t, p]) => document.body.dispatchEvent(new PointerEvent(t, { bubbles: true, detail: t === "click" ? 1 : 0, pointerType: p, pointerId: 1, isPrimary: true, clientX: 200, clientY: 300 })), [type, pointerType]);
      const taps = async () => (await page.waitForTimeout(60), (await eventsOf(page, "tap")).length);
      await send("click", "touch");
      assert.equal(await taps(), 0);
      await send("click", "mouse");
      assert.equal(await taps(), 0, "nothing went down in this chapter: it belongs to the tap that led here");
      await send("pointerdown", "mouse");
      await send("pointerup", "mouse");
      await send("click", "mouse");
      assert.equal(await taps(), 1, "a mouse");
      await page.waitForTimeout(1600);
      await send("click", "mouse");
      assert.equal(await taps(), 2, "a screen reader's press has no pointer at all");
      await page.context().close();
    });

    test("the click of a long press, seconds later and called a mouse's, leaves the selection alone", async () => {
      const page = await fresh();
      await read(page, [textChapter(20)]);
      const f = await inside(page, 0);
      const at = await onAWord(f);
      await finger(f, [at], { hold: 520 });
      await page.waitForTimeout(1600);
      await f.evaluate(([x, y]) => document.elementFromPoint(x, y).dispatchEvent(new PointerEvent("click", { bubbles: true, detail: 1, pointerType: "mouse", clientX: x, clientY: y })), at);
      await page.waitForTimeout(80);
      assert.equal((await eventsOf(page, "select")).at(-1).done, true);
      assert.equal((await eventsOf(page, "tap")).length, 0);
      await page.context().close();
    });

    test("on a busy page the click of a tap comes late: still one tap", async () => {
      const page = await fresh();
      await read(page, [textChapter(5), textChapter(6)]);
      await (await inside(page, 0)).evaluate(() => {
        document.addEventListener("pointerup", () => {
          for (const t = performance.now(); performance.now() - t < 700; );
        });
      });
      await page.touchscreen.tap(195, 320);
      await page.waitForTimeout(300);
      assert.equal((await eventsOf(page, "tap")).length, 1);
      await page.context().close();
    });

    test("the tap that leaves skim mode is not a tap on the page below", async () => {
      const page = await fresh();
      await read(page, [textChapter(5), textChapter(6)]);
      await page.evaluate(() => {
        const push = window.events.push;
        window.events.push = function (e) {
          if (e.type === "leaveSkim") window.view.receive({ type: "skim", on: false });
          return push.call(this, e);
        };
      });
      await say(page, { type: "skim", on: true, top: 60, bottom: 160 });
      await page.waitForTimeout(300);
      await page.touchscreen.tap(195, 320);
      await page.waitForTimeout(500);
      assert.equal((await eventsOf(page, "leaveSkim")).length, 1);
      assert.equal((await eventsOf(page, "tap")).length, 0);
      // Afterwards the page takes taps again.
      await page.touchscreen.tap(195, 320);
      await page.waitForTimeout(300);
      assert.equal((await eventsOf(page, "tap")).length, 1);
      await page.context().close();
    });

    test("a word said just as the page is turned by hand doesn't take it back", async () => {
      const page = await fresh();
      await read(page, [textChapter(20), textChapter(3)]);
      const speak = (word) => say(page, { type: "speak", chapter: 0, word, playing: true, follow: true });
      await speak(0);
      await after(page, () => say(page, { type: "turn", dir: 1 }), (x) => x.page === 1);
      await speak(1);
      await page.waitForTimeout(200);
      assert.equal((await lastPage(page)).page, 1);
      await page.waitForTimeout(400);
      await after(page, () => speak(2), (x) => x.page === 0 && x.reason === "voice");
      await page.context().close();
    });

    test("scrolling: a turn by a key or a button isn't taken back by the voice", async () => {
      const page = await fresh();
      await read(page, [textChapter(20)], { settings: { layout: "scroll" } });
      const f = await inside(page, 0);
      const speak = (word) => say(page, { type: "speak", chapter: 0, word, playing: true, follow: true });
      await speak(0);
      await say(page, { type: "turn", dir: 1 });
      await page.waitForTimeout(700); // longer than what is on its way when the page is turned
      await speak(1);
      await page.waitForTimeout(700);
      assert.ok((await f.evaluate(() => scrollY)) > 400, "still where the turn led");
      assert.equal((await lastPage(page)).reason, "scroll", "and the app has heard of it");
      await page.context().close();
    });

    test("swipes follow the finger: a short one goes back, a real one turns, at the end into the next chapter", async () => {
      const page = await fresh();
      await read(page, [textChapter(5), textChapter(6)]);
      const f = await inside(page, 0);
      const start = await lastPage(page);
      await finger(f, line([300, 400], [260, 402], 5), { step: 60 });
      await page.waitForTimeout(300);
      assert.equal(await f.evaluate(() => scrollX), 0);
      assert.equal((await lastPage(page)).page, 0);
      await finger(f, line([330, 400], [180, 404], 6), { up: null });
      assert.ok(Math.abs((await f.evaluate(() => scrollX)) - 150) <= 2, "it follows the finger");
      await f.evaluate(() => document.body.dispatchEvent(new PointerEvent("pointercancel", { bubbles: true, pointerId: 7, pointerType: "touch", clientX: 180, clientY: 404 })));
      await page.waitForTimeout(300);
      assert.equal(await f.evaluate(() => scrollX), 0, "let go by the system: back where it was");
      for (let p = (await lastPage(page)).page; p < start.pages - 1; p++) {
        await after(page, () => finger(f, line([330, 400], [120, 404], 6)), (x) => x.page === p + 1);
        await page.waitForTimeout(350);
      }
      assert.equal((await lastPage(page)).atEnd, true);
      const next = await after(page, () => finger(f, line([330, 400], [100, 404], 6)), (x) => x.chapter === 1);
      assert.deepEqual([next.first, next.page, next.reason], [0, 0, "turn"]);
      await page.waitForTimeout(400);
      const g = await inside(page, 1);
      const back = await after(page, () => finger(g, line([80, 400], [330, 404], 6)), (x) => x.chapter === 0);
      assert.equal(back.atEnd, true);
      await page.waitForTimeout(400);
      assert.equal(await page.evaluate(() => [...document.querySelectorAll(".np-frame:not([data-off])")].length), 1);
      assert.deepEqual(page.faults, []);
      await page.context().close();
    });

    test("pressing a word selects it; dragging on, and dragging a handle, change it", async () => {
      const page = await fresh();
      await read(page, [epubChapter(net.apiUrl, `<p style="text-indent:0;text-align:left">alpha beta <b id="g">gamma</b> delta epsilon zeta</p>${Array.from({ length: 12 }, () => `<p>${paragraph()}</p>`).join("")}`)]);
      const f = await inside(page, 0);
      const spot = (sel) => f.evaluate((s) => ((b) => [b.left + b.width / 2, b.top + b.height / 2])(document.querySelector(s).getBoundingClientRect()), sel);
      const at = await spot("#g");
      await finger(f, [at], { hold: 520 });
      await page.waitForTimeout(80);
      let s = (await eventsOf(page, "select")).filter((e) => e.done).at(-1);
      assert.deepEqual([s.start, s.end, s.text], [2, 2, "gamma"]);
      assert.equal((await eventsOf(page, "haptic")).length, 1);
      assert.equal((await eventsOf(page, "tap")).length, 0);
      const shown = await f.evaluate(() => [...document.querySelectorAll(".np-handle")].map((h) => getComputedStyle(h).display));
      assert.deepEqual(shown, ["block", "block"]);
      // The right handle, to the end of the line below.
      const h = await f.evaluate(() => ((b) => [b.left + b.width / 2 + 8, b.bottom - 10])(document.querySelector(".np-handle-end").getBoundingClientRect()));
      await finger(f, line(h, [h[0] + 20, h[1] + 40], 6));
      await page.waitForTimeout(80);
      s = (await eventsOf(page, "select")).filter((e) => e.done).at(-1);
      assert.equal(s.start, 2);
      assert.ok(s.end > 3, `${s.end}`);
      assert.ok(s.text.startsWith("gamma delta"));
      await finger(f, [[W / 2, 600]]);
      assert.equal((await eventsOf(page, "select")).at(-1).none, true);
      assert.equal((await eventsOf(page, "tap")).length, 0, "letting go of a selection isn't a tap");
      await page.context().close();
    });

    test("a finger that goes up without a word: the bar still comes, and the next tap is a tap", async () => {
      const page = await fresh();
      await read(page, [textChapter(20)]);
      const f = await inside(page, 0);
      await finger(f, [await onAWord(f)], { hold: 520, up: null });
      assert.equal((await eventsOf(page, "select")).at(-1).done, false, "the finger may still go on");
      await page.waitForTimeout(1300);
      const chosen = (await eventsOf(page, "select")).at(-1);
      assert.ok(chosen.done && chosen.text, JSON.stringify(chosen));
      await finger(f, [[W / 2, 600]], { id: 8 });
      assert.equal((await eventsOf(page, "select")).at(-1).none, true, "a tap beside it lets go");
      await finger(f, [[W / 2, 600]], { id: 9 });
      assert.equal((await eventsOf(page, "tap")).length, 1);
      // A page half pulled over goes back, and a pinch ends.
      await finger(f, line([330, 400], [180, 404], 6), { id: 10, up: null });
      await finger(f, [[W / 2, 600]], { id: 11 });
      await page.waitForTimeout(300);
      assert.equal(await f.evaluate(() => scrollX), 0);
      await f.evaluate(() => {
        const fire = (type, id, x) => document.body.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: id, pointerType: "touch", isPrimary: id === 12, clientX: x, clientY: 400 }));
        fire("pointerdown", 12, 150);
        fire("pointerdown", 13, 250);
        fire("pointermove", 13, 300);
      });
      await finger(f, [[W / 2, 600]], { id: 14 });
      const p = await eventsOf(page, "pinch");
      assert.deepEqual([p.at(-1).done, p.at(-1).scale], [true, 1.5]);
      assert.equal((await eventsOf(page, "tap")).length, 3, "every finger after them is one of its own");
      await page.context().close();
    });

    test("selected words that move with a new layout: the app hears where they are now", async () => {
      const page = await fresh();
      await read(page, [textChapter(20)]);
      const f = await inside(page, 0);
      await finger(f, [await onAWord(f)], { hold: 520 });
      await page.waitForTimeout(80);
      const before = (await eventsOf(page, "select")).at(-1);
      assert.equal(before.done, true);
      await say(page, { type: "style", settings: { size: 30 } });
      await page.waitForTimeout(400);
      const after = (await eventsOf(page, "select")).at(-1);
      assert.deepEqual([after.start, after.end, after.text, after.done], [before.start, before.end, before.text, true]);
      assert.notDeepEqual(after.box, before.box);
      const at = await f.evaluate(() => document.querySelector(".np-handle-start").getBoundingClientRect().left);
      assert.ok(Math.abs(after.box.left - at) < 30, "beside its handles");
      await page.context().close();
    });

    test("two fingers change the type size, and don't turn the page", async () => {
      const page = await fresh();
      await read(page, [textChapter(10)]);
      const f = await inside(page, 0);
      await f.evaluate(() => {
        const fire = (type, id, x, y) => document.body.dispatchEvent(new PointerEvent(type, { bubbles: true, pointerId: id, pointerType: "touch", clientX: x, clientY: y }));
        fire("pointerdown", 1, 150, 400);
        fire("pointerdown", 2, 250, 400);
        fire("pointermove", 2, 300, 400);
        fire("pointerup", 2, 300, 400);
        fire("pointerup", 1, 150, 400);
      });
      await page.waitForTimeout(60);
      const p = await eventsOf(page, "pinch");
      assert.deepEqual([p.at(-1).done, p.at(-1).scale], [true, 1.5]);
      assert.equal((await lastPage(page)).page, 0);
      await page.context().close();
    });

    test("the ruler: on a line, down a line, and on to the next screen", async () => {
      const page = await fresh();
      await read(page, [textChapter(20)]);
      const f = await inside(page, 0);
      await say(page, { type: "ruler", on: true });
      await page.waitForTimeout(60);
      const top = () => f.evaluate(() => document.getElementById("np-ruler").getBoundingClientRect().top);
      const a = await top();
      await say(page, { type: "line", by: 1 });
      await page.waitForTimeout(60);
      const b = await top();
      assert.ok(b - a > 14 && b - a < 90, `${a} → ${b}`);
      await after(page, () => page.evaluate(() => { for (let i = 0; i < 60; i++) window.view.receive({ type: "line", by: 1 }); }), (e) => e.page > 0);
      await page.context().close();
    });

    test("equations are typeset; one wider than the page is made to fit", async () => {
      const page = await fresh();
      await page.waitForFunction(() => window.up);
      await page.addScriptTag({ url: `${net.appUrl}/assets/math.js` });
      const wide = "\\mathcal{G}^{(2)}(\\rho_a,\\rho_b)=\\left|\\int d^2\\rho_o\\,A(\\rho_o)\\,g_a(\\rho_a,\\rho_o)\\,g_b(\\rho_b,\\rho_o)\\right|^2+\\langle I_a(\\rho_a)\\rangle\\langle I_b(\\rho_b)\\rangle+\\sum_{n=0}^{\\infty}\\frac{\\alpha^n}{n!}";
      const chapter = {
        kind: "text",
        blocks: [
          { kind: "text", text: sentence(12) },
          { kind: "text", parts: ["The state ", { tex: "|\\psi\\rangle", show: "|ψ⟩" }, " is entangled when ", { tex: "S>2", show: "S>2" }, " holds."] },
          { kind: "math", tex: wide, show: "G2" },
          { kind: "text", text: paragraph() },
        ],
      };
      await page.evaluate(
        async ({ chapter, colours, css }) => {
          const style = await (await fetch(css)).text();
          window.chapters = [chapter];
          window.mount({ mathCss: style, renderMath: (tex, display) => window.katex.renderToString(tex, { displayMode: display, throwOnError: false }) });
          window.view.receive({ type: "style", settings: {}, look: { colours }, insets: { top: 44, bottom: 48 } });
          window.view.receive({ type: "open", chapters: 1, at: { chapter: 0 } });
        },
        { chapter, colours: COLOURS, css: `${net.appUrl}/assets/math.css` },
      );
      await page.waitForFunction(() => window.last("page"));
      await page.waitForTimeout(300);
      const f = await inside(page, 0);
      const got = await f.evaluate(() => ({
        drawn: document.querySelectorAll(".katex-html").length,
        spoken: document.querySelectorAll("math").length,
        fits: [...document.querySelectorAll(".np-display")].map((d) => d.scrollWidth <= d.clientWidth + 1),
        fonts: [...document.fonts].filter((x) => x.status === "loaded" && /KaTeX/.test(x.family)).length,
      }));
      assert.deepEqual([got.drawn, got.spoken, got.fits], [3, 3, [true]]);
      assert.ok(got.fonts > 0, "KaTeX's own fonts are used");
      // 12 + (2 + eq + 3 + eq + 1) + eq: an equation is one word.
      const t = (await eventsOf(page, "tokens"))[0].count;
      const last = await page.evaluate(() => window.chapters[0].blocks[3].text.split(" ").length);
      assert.equal(t, 12 + 8 + 1 + last);
      assert.equal((await eventsOf(page, "needMath")).length, 0);
      await page.context().close();
    });

    test("older engines without the highlight API get boxes over the words", async () => {
      const page = await fresh();
      await read(page, [textChapter(6)], { options: { noHighlightApi: true } });
      await say(page, { type: "marks", items: [{ id: "a", chapter: 0, start: 8, end: 12, color: "green" }] });
      await say(page, { type: "speak", chapter: 0, word: 20, playing: true, follow: true });
      await page.waitForTimeout(80);
      const f = await inside(page, 0);
      assert.ok(await f.evaluate(() => document.querySelectorAll(".np-box.np-green").length >= 1 && document.querySelectorAll(".np-box.np-word").length === 1));
      await page.context().close();
    });

    test("fast enough: a 12 000-word chapter opens, and a spoken word costs next to nothing", async () => {
      const page = await fresh();
      const blocks = Array.from({ length: 180 }, () => ({ kind: "text", text: sentence(67) }));
      const t0 = Date.now();
      await read(page, [{ kind: "text", blocks }]);
      const opened = Date.now() - t0;
      const p = await lastPage(page);
      assert.equal(p.words, 12060);
      const f = await inside(page, 0);
      // (Firefox doesn't let a test pretend to be the host page.)
      const cost = name === "firefox" ? 0 : await f.evaluate(async (origin) => {
        const say = (word) => window.dispatchEvent(new MessageEvent("message", { source: parent, origin, data: { __nph: { type: "speak", word, show: "word", playing: true, follow: true } } }));
        const t = performance.now();
        for (let i = 0; i < 200; i++) say(i);
        if ([...CSS.highlights.get("np-word")].length !== 1) throw new Error("the word wasn't marked");
        return (performance.now() - t) / 200;
      }, net.appUrl);
      console.log(`${name}: opened in ${opened} ms, ${cost.toFixed(3)} ms per spoken word, ${p.pages} screens`);
      assert.ok(opened < 4000);
      assert.ok(cost < 3);
      await page.context().close();
    });
  });
}
