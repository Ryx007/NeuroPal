// The reader's study tools in a real browser, against a real API with a
// stand-in for the model:
//   node scripts/qa/dev-api.cjs 4430 --cors http://127.0.0.1:4321 &
//   node scripts/qa/web-study.mjs --web http://127.0.0.1:4321 --api http://127.0.0.1:4430 --out shots
//   … --browser webkit|firefox   --only tools,keys   (parts run on their own)
//   … --stop-api <pid of the dev API>   (stops it at the end, to see Study say so)
import assert from "node:assert/strict";
import { parseQuiz } from "../../src/components/app/reader/study/quizParse.ts";
import { account, API, api, arg, axe, check, documents, finish, fits, launch, open, OUT, part, session, soon, until, want, WEB } from "./lib.mjs";
import { chapter, pageMark, phrase, select, show, turning, words } from "./reader.mjs";

const browser = await launch();
const docs = await documents();
const PAPER = docs("Twelve pages on two detectors");
const OTHER = docs("Correlation plenoptic");
const BOOK = docs("The Long Crossing");
const { token } = await session();
/** Every document at its beginning. */
const fresh = () => Promise.all([PAPER, OTHER, BOOK].map((doc) => api(`/documents/${doc}/progress`, { token, method: "PATCH", json: { progress: 0, lastWordIndex: 0, lastPage: doc === BOOK ? 0 : 1, at: new Date().toISOString() } })));

const button = (scope, name) => scope.getByRole("button", { name });
/** "Explain this", from the menu of the words that are selected. */
const explainThis = async (page) => {
  await button(page.getByRole("toolbar", { name: "Selected words" }), "More").click();
  await button(page, "Explain this").click();
};
const CALLS = /\/api\/documents\/[^/?#]+\/(summarize|quiz|cheatsheet|flashcards|explain)$/;
const answer = (status, body) => (route) => route.fulfill({ status, contentType: "application/json", headers: { "Access-Control-Allow-Origin": "*", "Access-Control-Expose-Headers": "*" }, body: JSON.stringify(body) });

/** Study is beside the page, or a sheet on a phone. */
const study = (page) => page.getByRole("complementary", { name: "Study" }).or(page.getByRole("dialog", { name: "Study" }));
async function openStudy(page, tool) {
  const more = button(page, "More").first();
  for (let i = 0; i < 3 && !(await more.isVisible()); i++) {
    await page.mouse.click(page.viewportSize().width / 2, page.viewportSize().height / 2); // the bars are put away
    await until(() => more.isVisible(), 1500);
  }
  await more.click();
  await button(page.getByRole("dialog", { name: "More" }), "Study").click();
  await study(page).waitFor();
  if (tool) await pick(page, tool);
}
const pick = (page, tool) => study(page).getByRole("tab", { name: new RegExp(`^${tool}`) }).click();
/** This document is open, with its words. */
const opened = (page, title) => until(async () => (await page.title()).startsWith(title) && (await words(page).catch(() => [])).length > 0, 10000);
/** What a screen reader was told, waiting a little for it. */
const said = (page, re) => until(() => page.evaluate((src) => new RegExp(src).test([...document.querySelectorAll("[aria-live]")].map((n) => n.textContent).join(" | ")), re.source), 5000);
/** The next call for this tool fails like that (the browser may ask first whether it may call). */
const failing = async (page, tool, how) => {
  let used = false;
  await page.route(new RegExp(`/api/documents/[^/]+/${tool}$`), (route) => {
    if (used || route.request().method() !== "POST") return route.fallback();
    used = true;
    return how(route);
  });
};
/** Calls wait here until they are let go. */
async function gate(page) {
  let holding = false;
  const held = [];
  await page.route(CALLS, async (route) => {
    if (holding) await new Promise((r) => held.push(r));
    await route.fallback().catch(() => undefined);
  });
  return { hold: () => (holding = true), letGo: () => ((holding = false), held.splice(0).forEach((r) => r())) };
}
const count = (panel, name) => panel.getByRole("heading", { name }).count();
const active = (page) => page.evaluate(() => document.activeElement?.textContent?.trim().replace(/\s+/g, " ") ?? "");

await part("quiz", async () => {
  const q = parseQuiz("Here are three.\n\n1. **[easy]** What is A?\n   **Answer:** A thing.\n\n2. **[hard]** Derive B.\n   **Answer:** Two steps:\n   1. one\n   2. two\n\n3. **[medium]** Why C?\n   **Answer:** Because.");
  assert.equal(q?.items.length, 3);
  check(q.items[1].answer.split("\n").length === 3 && q.items[0].level === "easy" && q.intro === "Here are three.", "questions, levels, and answers with a list inside");
  const shapes = [
    "**1.** [easy] What?\n**Answer**: That.\n**2.** [hard] Why?\n*Answer:* Because.",
    "### Question 1 [easy]\nWhat?\n\n**Answer:** That.\n\n### Question 2 [medium]\nWhy?\n\n**Answer:** Because.",
    "1. What?\nAnswer: that.\n2. Why?\nAnswer: because.",
    "1. **[easy]** What? **Answer:** That.\n2. **[easy]** Why? **Answer:** Because.",
  ];
  check(shapes.every((s) => parseQuiz(s)?.items.filter((i) => i.question && i.answer).length === 2), "in the other shapes models write, too");
  check(parseQuiz("Just prose, no questions.") === null && parseQuiz("[".repeat(60000)) === null, "anything else stays as it came");
});

await part("tools", async () => {
  for (const [size, look] of [["desktop", "signal"], ["phone", "classic-light"]]) {
    const phone = size === "phone";
    await fresh();
    const v = await open(browser, { size, look });
    const { page } = v;
    const requests = [];
    page.on("request", (r) => requests.push({ url: r.url(), method: r.method(), body: r.postData() }));
    const wait = await gate(page);
    await show(page, PAPER);
    await turning(page, () => page.keyboard.press("ArrowRight"));
    if (!phone) await button(page, "Listen").first().click();
    if (phone) await openStudy(page);
    else await page.keyboard.press("s");
    const panel = study(page);
    await panel.waitFor();
    await soon(async () => (await panel.getAttribute("role")) === (phone ? "dialog" : null) || phone === ((await panel.evaluate((x) => x.tagName)) === "DIALOG"), `${size}: Study opens ${phone ? "as a sheet" : "beside the page"}`);

    // Summary.
    wait.hold();
    await button(panel, "Make a summary").click();
    await soon(async () => (await button(panel, "Cancel").isVisible()) && (await said(page, /Making your summary/)), `${size}: a summary is on its way, can be cancelled, and is announced`);
    if (!phone) await soon(() => button(page, "Pause").first().isVisible(), `${size}: reading aloud goes on meanwhile`);
    await axe(page, `${size}: working`);
    wait.letGo();
    check(await until(() => count(panel, "What it is about"), 10000), `${size}: it arrives, with its headings`);
    await soon(async () => (await panel.locator("li strong").count()) > 0 && (await panel.getByText(/^Intuitive summary, made /).count()) === 1 && (await said(page, /Summary ready\./)), `${size}: with its lists, when it was made, and announced`);
    await axe(page, `${size}: summary`);
    await fits(page, `${size}: summary`);
    await page.screenshot({ path: `${OUT}/study-summary-${size}.png` });
    if (!phone) await button(page, "Pause").first().click();
    const source = panel.getByRole("button", { name: /^Source \d/ }).last();
    const before = await pageMark(page);
    await source.click();
    check(await until(async () => (await pageMark(page).catch(() => before)) !== before, 6000), `${size}: a source leads to its page`);
    if (phone) {
      await soon(async () => !(await panel.isVisible()), "phone: and the sheet makes room for it");
      await openStudy(page);
    }
    await failing(page, "summarize", answer(502, { error: "bad" }));
    await button(panel, "Make a new one").click();
    check(await until(() => panel.getByText("The model couldn’t make your summary this time.").count(), 5000), `${size}: a failure is said in words`);
    await soon(async () => (await count(panel, "What it is about")) === 1 && (await button(panel, "Make a new one").count()) === 1, `${size}: and the summary from before stays`);

    // Quiz.
    await pick(page, "Quiz");
    await panel.getByRole("button", { name: "5 questions", exact: true }).click();
    await button(panel, "Hard").click();
    await button(panel, "Make a quiz").click();
    check(await until(() => panel.getByText(/^Question 5 of 5$/).count(), 10000), `${size}: a quiz of five questions`);
    const sent = requests.filter((r) => /\/quiz$/.test(r.url) && r.method === "POST").pop()?.body;
    check(sent === JSON.stringify({ count: 5, difficulty: "hard" }), `${size}: with the number and difficulty that were picked`, sent);
    await soon(async () => (await panel.getByText("Answer", { exact: true }).count()) === 0, `${size}: answers are hidden`);
    await button(panel, "Show answer to question 1").click();
    await soon(async () => (await panel.getByText("Answer", { exact: true }).count()) === 1 && (await button(panel, "Hide answer to question 1").getAttribute("aria-expanded")) === "true", `${size}: until one asks for one`);
    await axe(page, `${size}: quiz`);
    await failing(page, "quiz", answer(429, { error: "daily AI limit reached" }));
    await button(panel, "Make a new one").click();
    check(await until(() => panel.getByText(/today’s limit for AI answers/).count(), 5000), `${size}: the day's limit is explained`);

    // Cheat sheet.
    await pick(page, "Cheat sheet");
    await button(panel, "Make a cheat sheet").click();
    await soon(async () => (await panel.getByText("⟨").count()) > 0 && !(await panel.innerText()).includes("\\langle"), `${size}: a cheat sheet, its equations as signs, not as code`);
    await axe(page, `${size}: cheat sheet`);
    await fits(page, `${size}: cheat sheet`);
    await failing(page, "cheatsheet", answer(503, { error: "busy" }));
    await button(panel, "Make a new one").click();
    check(await until(() => panel.getByText(/busy or out of quota right now/).count(), 5000), `${size}: a busy service is explained`);

    // Flashcards.
    await pick(page, "Flashcards");
    await button(panel, "Make flashcards").click();
    check(await until(() => panel.getByText("0 recalled, 15 to go").count(), 10000), `${size}: a deck of cards`);
    const front = () => panel.getByText("Question", { exact: true }).locator("..").innerText();
    const first = await front();
    await button(panel, "Show answer").click();
    await soon(async () => /^Answer/.test(await active(page)), `${size}: the answer gets the focus`);
    await axe(page, `${size}: flashcards`);
    await button(panel, /^Again/).click();
    await soon(async () => (await front()) !== first && (await panel.getByText("0 recalled, 15 to go").count()) === 1 && /^Question/.test(await active(page)), `${size}: Again brings a card back later`);
    await button(panel, "Show answer").click();
    // (a deck that another tab made meanwhile)
    const decks = "np.app.studydecks.v1";
    const beside = await v.context.newPage();
    await beside.goto(`${WEB}/app/`);
    await beside.evaluate(
      ({ key, deck }) => {
        const area = localStorage.getItem(key) ? localStorage : sessionStorage;
        area.setItem(key, JSON.stringify({ ...JSON.parse(area.getItem(key) ?? "{}"), beside: deck }));
      },
      { key: decks, deck: { cards: [{ front: "a", back: "b" }], generatedAt: new Date().toISOString(), queue: [0], recalled: 0 } },
    );
    await beside.close();
    await button(panel, /^Got it/).click();
    await soon(async () => (await panel.getByText("1 recalled, 14 to go").count()) === 1, `${size}: Got it puts it away`);
    const kept = await page.evaluate((key) => JSON.parse(localStorage.getItem(key) ?? "{}"), decks);
    check(Boolean(kept.beside) && Object.keys(kept).length === 2, `${size}: and takes nothing away from the deck of another tab`, Object.keys(kept));
    await failing(page, "flashcards", answer(502, { error: "bad" }));
    await button(panel, "Make a new deck").click();
    await soon(async () => (await panel.getByText(/couldn’t make your flashcards/).count()) === 1 && (await panel.getByText("1 recalled, 14 to go").count()) === 1, `${size}: when a new deck isn't made, the old one stays`);

    // Closed and open again, and another document.
    if (phone) await button(panel, "Close").click();
    else await page.keyboard.press("Escape");
    await openStudy(page, "Summary");
    await soon(async () => (await count(panel, "What it is about")) === 1, `${size}: closing Study keeps what was made`);
    await pick(page, "Quiz");
    await soon(async () => (await button(panel, "Hide answer to question 1").count()) === 1, `${size}: and what was opened`);
    wait.hold();
    await pick(page, "Summary");
    await button(panel, "Make a new one").click();
    await button(panel, "Cancel").click();
    await soon(async () => (await count(panel, "What it is about")) === 1 && (await said(page, /Stopped\. Your summary wasn’t made/)), `${size}: Cancel stops, and keeps the earlier one`);
    wait.letGo();
    await page.evaluate((to) => window.history.pushState(null, "", to), `${new URL(WEB).pathname.replace(/\/$/, "")}/app/read/?doc=${OTHER}`);
    await opened(page, "Correlation");
    await openStudy(page, "Summary");
    await soon(async () => (await button(panel, "Make a summary").count()) === 1 && (await count(panel, "What it is about")) === 0, `${size}: another document starts empty`);
    await page.goBack();
    await opened(page, "Twelve");
    await openStudy(page, "Summary");
    await soon(async () => (await count(panel, "What it is about")) === 1, `${size}: and the first one still has its own`);
    await page.reload();
    await chapter(page);
    await openStudy(page, "Flashcards");
    await soon(async () => (await panel.getByText("1 recalled, 14 to go").count()) === 1, `${size}: the deck is still there after a reload`);

    const own = [new URL(WEB).origin, new URL(API).origin];
    const elsewhere = requests.filter((r) => /^http/.test(r.url) && !own.includes(new URL(r.url).origin));
    check(elsewhere.length === 0, `${size}: nothing goes anywhere else`, elsewhere[0]?.url);
    const fields = { summarize: ["depth"], quiz: ["count", "difficulty"], cheatsheet: [], flashcards: ["count"], explain: ["depth", "passage"] };
    const odd = requests.filter((r) => r.method === "POST" && CALLS.test(r.url)).filter((r) => Object.keys(JSON.parse(r.body || "{}")).some((k) => !fields[CALLS.exec(r.url)[1]].includes(k)));
    check(odd.length === 0, `${size}: and only what a tool needs is sent`, odd[0]?.body);
    const bad = v.errors.filter((e) => !/429|50[23]|Failed to load/.test(e));
    check(bad.length === 0, `${size}: no errors in the console`, bad[0]);
    await v.close();
  }
});

await part("explain", async () => {
  await fresh();
  const v = await open(browser);
  const { page } = v;
  const sent = [];
  page.on("request", (r) => r.method() === "POST" && /\/explain$/.test(r.url()) && sent.push(JSON.parse(r.postData())));
  const panel = study(page);
  for (const [doc, what] of [[PAPER, "a paper"], [BOOK, "a book"]]) {
    await show(page, doc);
    if (doc === BOOK) for (let i = 0; i < 12 && !(await phrase(page, 12, 4)); i++) await turning(page, () => page.keyboard.press("ArrowRight"));
    const some = await phrase(page, 12, 4);
    await select(page, some);
    await explainThis(page);
    await panel.waitFor();
    await soon(async () => (await panel.getByRole("tab", { name: "Explain" }).getAttribute("aria-selected")) === "true" && (await panel.locator("blockquote").innerText()) === some, `${what}: Explain this opens Study with the passage`);
    check(await until(() => count(panel, "In plain words"), 10000), `${what}: and explains it`);
    const last = sent[sent.length - 1];
    check(last.passage === some && last.depth === "intuitive" && Object.keys(last).length === 2, `${what}: from the passage alone`, last);
    await button(panel, "Explain the sentence I’m at").click();
    check(await until(() => sent[sent.length - 1] !== last && sent[sent.length - 1].passage.split(/\s+/).length > 3, 5000), `${what}: or the sentence one is at`, sent[sent.length - 1]);
    await page.keyboard.press("Escape");
  }
  await axe(page, "explain");

  // The server can't be reached.
  await show(page, PAPER);
  await openStudy(page, "Explain");
  await failing(page, "explain", (route) => route.abort());
  await button(panel, "Explain the sentence I’m at").click();
  check(await until(() => panel.getByText(/Can’t reach your NeuroPal server right now/).count(), 5000), "without the server it says so");

  // What a model writes is text, whatever it looks like.
  await failing(page, "explain", answer(200, { answer: 'Look: <img src=x onerror="window.pwned=1"> <script>window.pwned=2</script> [click](javascript:window.pwned=3) and [this](https://example.com/a).', citations: [] }));
  await button(panel, "Explain the sentence I’m at").click();
  await panel.getByText(/^Look:/).waitFor({ timeout: 8000 });
  const odd = await panel.evaluate((el) => ({ tags: el.querySelectorAll("img, script").length, js: [...el.querySelectorAll("a")].filter((a) => !/^https:/.test(a.href)).length, pwned: window.pwned ?? null, links: el.querySelectorAll('a[href="https://example.com/a"]').length }));
  check(odd.tags === 0 && odd.js === 0 && odd.pwned === null && odd.links === 1, "what the model writes never runs", odd);
  await v.close();

  // Words about a person, not about physics: answered here, with people to call.
  const w = await open(browser);
  await w.page.route(`**/api/documents/${OTHER}/text**`, async (route) => {
    const r = await route.fetch();
    await route.fulfill({ response: r, body: (await r.text()).replace("Ordinary plenoptic cameras", "I want to die") });
  });
  const calls = [];
  w.page.on("request", (r) => /\/explain$/.test(r.url()) && calls.push(r.url()));
  await show(w.page, OTHER);
  await select(w.page, "I want to die");
  await explainThis(w.page);
  await soon(async () => (await study(w.page).getByRole("link", { name: /112/ }).count()) > 0 && calls.length === 0, "a passage that sounds like a crisis is never sent, and leads to people");
  await w.close();
});

await part("keys", async () => {
  await fresh();
  const v = await open(browser);
  const { page } = v;
  await show(page, PAPER);
  const tabTo = async (name, most = 14) => {
    for (let i = 0; i < most; i++) {
      await page.keyboard.press("Tab");
      if ((await active(page)).startsWith(name)) return true;
    }
    return false;
  };
  await page.keyboard.press("s");
  check(await until(async () => (await active(page)) === "Summary", 3000), "S opens Study, on its first tool");
  for (let i = 0; i < 3; i++) await page.keyboard.press("ArrowRight");
  await soon(async () => (await active(page)) === "Flashcards", "arrows go through the tools", () => active(page));
  check(await tabTo("Make flashcards"), "Tab leads to its button");
  await page.keyboard.press("Enter");
  check(await until(async () => /^Question/.test(await active(page)), 10000), "a new deck starts on its first question");
  check(await tabTo("Show answer", 3), "then Show answer");
  await page.keyboard.press("Enter");
  await soon(async () => /^Answer/.test(await active(page)), "Enter shows it", () => active(page));
  check((await tabTo("Again", 2)) && (await tabTo("Got it", 2)), "then Again and Got it");
  await page.keyboard.press("Enter");
  await soon(async () => (await study(page).getByText(/^1 recalled, \d+ to go$/).count()) === 1 && /^Question/.test(await active(page)), "and the next question");
  await page.keyboard.press("Escape");
  await soon(async () => !(await study(page).count()), "Escape closes Study");
  await v.close();
});

await part("not ready", async () => {
  const v = await open(browser);
  const { page } = v;
  await show(page, PAPER);
  const panel = study(page);
  await page.keyboard.press("s");
  await panel.waitFor();
  await failing(page, "summarize", answer(409, { error: "document not ready (status: embedding)" }));
  await button(panel, "Make a summary").click();
  check(await until(() => panel.getByText("This document is still being prepared. Try again in a minute.").count(), 5000), "a document that isn't ready is explained");
  await v.context.setOffline(true);
  await button(panel, "Try again").click();
  check(await until(() => panel.getByText("You’re offline right now. Connect again, then try again.").count(), 5000), "offline is, too");
  await v.context.setOffline(false);
  await button(panel, "Try again").click();
  check(await until(() => count(panel, "What it is about"), 10000), "and Try again goes on");
  await v.close();
});

await part("signing out", async () => {
  const who = await account("qa-decks@example.com", "qa-decks-password", "Decks");
  const v = await open(browser, { session: who.session });
  const { page } = v;
  await page.goto(`${WEB}/app/settings/#account`);
  await page.evaluate(() => localStorage.setItem("np.app.studydecks.v1", JSON.stringify({ x: { cards: [{ front: "a", back: "b" }], generatedAt: new Date().toISOString(), queue: [0], recalled: 0 } })));
  await button(page, "Sign out").first().click();
  await page.getByText(/^Signed out\./).waitFor({ timeout: 8000 });
  check((await page.evaluate(() => localStorage.getItem("np.app.studydecks.v1"))) === null, "flashcards leave this device with their person");
  await v.close();
});

const pid = Number(arg("stop-api", "0"));
if (pid && want("server"))
  await part("server", async () => {
    const v = await open(browser);
    await show(v.page, PAPER);
    await v.page.keyboard.press("s");
    const panel = study(v.page);
    await panel.waitFor();
    process.kill(pid, "SIGTERM");
    await until(() => api("/auth/config").then(() => false, () => true), 15000, 300);
    await button(panel, "Make a summary").click();
    check(await until(() => panel.getByText(/Can’t reach your NeuroPal server right now/).count(), 10000), "when the server is gone, Study says so and what to do");
    await v.close();
  });

await browser.close();
finish();
