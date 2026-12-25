// The app around the reader, and the public pages, in a real browser against
// a real API:
//   node scripts/qa/dev-api.cjs 4410 --cors http://127.0.0.1:4321 &
//   node scripts/qa/web-shell.mjs --web http://127.0.0.1:4321 --api http://127.0.0.1:4410 --out shots
//   … --browser webkit|firefox   --only signin,calm   (parts run on their own)
// The site must be the built one (npm run build && npm start).
import { execFile } from "node:child_process";
import { cpSync, existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { account, API, api, axe, BROWSER, check, EMAIL, finish, fits, launch, LOOKS, open, OUT, part, PASSWORD, section, sleep, soon, until, WEB } from "./lib.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const browser = await launch();
const run = Date.now().toString(36);

const button = (scope, name) => scope.getByRole("button", { name });
const shows = (what, ms = 6000) => what.first().waitFor({ state: "visible", timeout: ms }).then(() => true, () => false);
const noErrors = (v, what, but = /$^/) => {
  const list = v.errors.filter((e) => !but.test(e));
  check(list.length === 0, `${what}: no errors in the console`, list.slice(0, 3).join(" | "));
};
/** What stands under a field, as a screen reader gets it. */
const under = (field) => field.evaluate((el) => document.getElementById(el.getAttribute("aria-describedby") ?? "")?.textContent ?? "");
const focused = (page) => page.evaluate(() => document.activeElement?.getAttribute("aria-label") || document.activeElement?.textContent?.trim() || document.activeElement?.tagName);
/** Answers made up here need the headers a browser asks for from another origin. */
const answer = (status, body, headers = {}) => (route) =>
  route.fulfill({
    status,
    contentType: "application/json",
    headers: { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "*", "Access-Control-Allow-Methods": "*", "Access-Control-Expose-Headers": "*", ...headers },
    body: JSON.stringify(body),
  });
async function signIn(page, who) {
  await page.getByLabel("Email").fill(who.email);
  await page.getByLabel("Password", { exact: true }).fill(who.password);
  await button(page, "Sign in").click();
}
const gate = (page) => page.getByRole("heading", { level: 1, name: "Sign in to NeuroPal" });

// One account for the day, Pal and the settings, new for this run and deleted at its end.
const dee = await account(`qa-shell-${run}@example.com`, "qa-shell-password", "Dee");

await part("signin", async () => {
  const v = await open(browser, { signedIn: false });
  const { page, context } = v;
  await page.goto(`${WEB}/app/library/`);
  check(await shows(gate(page)), "signed out, every page asks to sign in");
  await soon(async () => (await page.title()) === "Sign in · NeuroPal", "the tab says so too", () => page.title());
  check(await shows(page.getByText(new URL(API).host)), "it says which server");
  const email = page.getByLabel("Email");
  const password = page.getByLabel("Password", { exact: true });
  await button(page, "Sign in").click();
  await soon(async () => /Type your email/.test(await under(email)) && (await email.evaluate((x) => x === document.activeElement)), "what is missing stands under its field, which gets the focus");
  await email.fill(EMAIL);
  await password.fill("not-the-password");
  await button(page, "Show the password").click();
  await soon(async () => (await password.getAttribute("type")) === "text", "the eye shows the password");
  await button(page, "Sign in").click();
  check(await until(async () => /don’t match an account/.test(await under(password)), 8000), "a wrong password is said under its field", await under(password));
  await page.route("**/api/auth/login", answer(429, { error: "too many" }, { "Retry-After": "42" }));
  await password.fill("again");
  await button(page, "Sign in").click();
  check(await shows(page.getByText(/^Too many tries\. Try again in 4\d s\.$/)), "too many tries: how long to wait");
  await page.unroute("**/api/auth/login");
  await page.reload();
  await context.setOffline(true);
  await email.fill(EMAIL);
  await password.fill(PASSWORD);
  await button(page, "Sign in").click();
  check(await shows(page.getByText("You’re offline. Connect, then try again.")), "offline: said in plain words");
  await context.setOffline(false);
  await password.fill(PASSWORD);
  await button(page, "Sign in").click();
  check(await shows(page.getByRole("heading", { level: 1, name: "Library" }), 10000), "the right one opens the page that was asked for");
  await soon(() => page.evaluate(() => Boolean(sessionStorage.getItem("np.session")) && !localStorage.getItem("np.session.kept")), "not kept: this tab only");

  await page.goto(`${WEB}/app/settings/#account`);
  await button(page, "Sign out").first().click();
  check(await shows(page.getByText(/^Signed out\./)), "signing out says so");
  await page.getByRole("switch", { name: "Keep me signed in on this device" }).click();
  await signIn(page, { email: EMAIL, password: PASSWORD });
  check(await until(() => page.evaluate(() => Boolean(localStorage.getItem("np.session.kept")) && !sessionStorage.getItem("np.session")), 8000), "kept: on this device");
  await page.goto(`${WEB}/app/settings/#account`);
  await button(page, "Sign out").first().click();

  await button(page, "Create an account").click();
  await email.fill("new@example.com");
  await page.getByLabel(/^Password, at least 8/).fill("short");
  await button(page, "Create the account").click();
  await soon(async () => /at least 8/.test(await under(page.getByLabel(/^Password, at least 8/))), "a new account: a short password is refused under its field");
  await page.getByLabel(/^Password, at least 8/).fill("long-enough-password");
  await page.getByLabel("Invite code").fill("wrong-code");
  await button(page, "Create the account").click();
  check(await until(async () => /isn’t right/.test(await under(page.getByLabel("Invite code"))), 8000), "a wrong invite code, too");

  await button(page, "Change the server").click();
  const server = page.getByLabel("Your server’s address");
  await server.fill("http://192.168.1.20:4000");
  await button(page, "Use this address").click();
  await soon(async () => /https address/.test(await under(server)), "an address this page can't talk to is explained", () => under(server));
  await button(page, "Cancel").click();
  await axe(page, "sign-in");
  noErrors(v, "sign-in", /401|403|429|Failed to load/);
  await v.close();

  // A server for one person: nothing to sign in to.
  const w = await open(browser, { signedIn: false });
  await w.page.route("**/api/auth/config", answer(200, { localMode: true, signup: "closed" }));
  await w.page.route("**/api/auth/me", answer(200, { id: "local", email: "", name: "Owner" }));
  await w.page.goto(`${WEB}/app/`);
  await w.page.getByRole("heading", { level: 1, name: "Open your NeuroPal" }).waitFor({ timeout: 8000 });
  await button(w.page, "Go on").click();
  check(await shows(w.page.getByRole("heading", { level: 1, name: /, Owner$/ }), 8000), "a server for one person opens without a password");
  await w.close();
});

await part("calm", async () => {
  const v = await open(browser, { session: dee.session });
  const { page } = v;
  await page.goto(`${WEB}/app/library/`);
  await page.getByRole("heading", { level: 1, name: "Library" }).waitFor();
  await sleep(800);
  const asked = [];
  const watch = (r) => r.url().startsWith(API) && asked.push(r.url());
  page.on("request", watch);
  await page.keyboard.press("c");
  const layer = page.getByRole("dialog", { name: "Calming steps" });
  check(await shows(layer.getByRole("heading", { name: "Cold water" })), "C opens the calming steps over the page");
  await layer.getByText("Talk to someone", { exact: true }).click();
  await soon(async () => (await layer.getByRole("link", { name: "112" }).getAttribute("href")) === "tel:112" && (await layer.getByRole("link", { name: /02 2327 2327/ }).count()) === 1, "with people to call one tap away");
  await axe(page, "calming steps");
  for (const title of ["Move hard", "Breathe out slowly", "Tense and let go"]) {
    await button(layer, "Next").click();
    check(await shows(layer.getByRole("heading", { name: title })), `then: ${title}`);
  }
  await button(layer, "I’m OK for now").click();
  await soon(async () => !(await layer.isVisible()) && page.url().endsWith("/app/library/"), "and back to where one was");
  page.off("request", watch);
  check(asked.length === 0, "no server is asked for anything", asked[0]);

  await page.getByRole("link", { name: "Calm" }).click();
  await layer.waitFor();
  await page.goBack();
  await soon(async () => !(await layer.isVisible()) && page.url().endsWith("/app/library/"), "Back closes them");
  await soon(async () => (await focused(page)) === "Calm", "and the focus is where it was", () => focused(page));
  await page.goto(`${WEB}/app/calm/`);
  check(await shows(page.getByRole("heading", { name: "Cold water" })), "they have an address of their own");
  await v.close();

  // Without scripts (switched off, or one of them cut off on a bad line).
  const bare = await browser.newContext({ javaScriptEnabled: false });
  const plain = await bare.newPage();
  await plain.goto(`${WEB}/app/calm/`);
  const text = async () => plain.locator("body").innerText();
  await soon(async () => /Cold water/.test(await text()) && /Breathe out slowly/.test(await text()), "without any script every step is on the page");
  await plain.getByText("Talk to someone", { exact: true }).click();
  await soon(async () => plain.locator('a[href="tel:112"]').first().isVisible(), "and the numbers open");
  await bare.close();
  const w = await open(browser, { signedIn: false });
  await w.page.goto(`${WEB}/app/`);
  await button(w.page, "Calming steps").click();
  check(await shows(w.page.getByRole("heading", { name: "Cold water" })), "and need no account");
  await w.close();
});

await part("home", async () => {
  const v = await open(browser, { session: dee.session });
  const { page } = v;
  await page.goto(`${WEB}/app/`);
  check(await shows(page.getByRole("heading", { level: 1, name: /^(Good (morning|afternoon|evening)|Hello), Dee$/ })), "Home greets by name");
  const slider = page.getByRole("slider");
  await slider.focus();
  for (const k of ["End", "PageDown", "PageDown", "PageDown", "PageDown", "PageDown"]) await page.keyboard.press(k);
  await soon(async () => (await slider.getAttribute("aria-valuetext")) === "A bit off, 50", "the slider moves with the keys", () => slider.getAttribute("aria-valuetext"));
  const checkins = () => page.evaluate(() => JSON.parse(localStorage.getItem("np.app.day.v1") ?? "{}").checkins ?? []);
  check((await checkins()).length === 0, "and nothing is saved on the way");
  await sleep(1300);
  const list = await checkins();
  check(list.length === 1 && list[0].state === "yellow", "one check-in, where it came to rest", list);
  check(await slider.isVisible(), "it stays open while the focus is on it");
  await page.keyboard.press("Tab");
  await page.keyboard.press("Tab");
  await page.keyboard.press("Tab");
  await page.keyboard.press("Tab");
  check(await shows(page.getByText(/^A bit off since \d\d:\d\d$/)), "then it folds to one line");
  await button(page, "Change how you are").click();
  await button(page, "Overwhelmed").click();
  check(await shows(button(page, "Open the calming steps")), "Overwhelmed offers the calming steps");
  await soon(async () => (await focused(page))?.startsWith("Change"), "the focus moves on to Change", () => focused(page));
  await soon(async () => (await page.getByRole("heading", { name: "Minimum day" }).count()) === 0, "and puts the rest away");
  await button(page, "Show the rest of today").click();
  check(await shows(page.getByRole("heading", { name: "Minimum day" })), "one tap away");
  await button(page, "Change how you are").click();
  await button(page, "Okay").click();

  // An anchor.
  await button(page, "Add an anchor").click();
  const dialog = page.getByRole("dialog", { name: "Anchors" });
  await button(dialog, "Save").click();
  await soon(async () => /Give it a name/.test(await under(dialog.getByLabel("Name"))), "an anchor needs a name");
  await dialog.getByLabel("Name").fill("Water break");
  await page.keyboard.press("Escape");
  check(await shows(dialog.getByText("This isn’t saved yet.")), "closing with something typed asks first");
  await dialog.getByLabel("Time").fill("23:59");
  await button(dialog, "Save").click();
  check(await shows(dialog.getByRole("button", { name: /^Water break 23:59/ })), "it is in the list");
  await axe(page, "anchors");
  await page.keyboard.press("Escape");
  check(await shows(page.getByRole("heading", { name: "Next: Water break" })), "and next on Home");
  await button(page, /^Done with Water break/).click();
  check(await shows(button(page, "Anchors: all done for today")), "Done puts it behind one");
  await soon(async () => (await page.getByRole("button", { name: "Something else" }).count()) === 1, "and Pal suggests something instead");

  // The minimum day.
  const day = page.getByRole("region", { name: "Minimum day" });
  await day.getByText("Walk", { exact: true }).click();
  check(await shows(day.getByText("1 of 3 done")), "a tick counts");
  await button(day, /^Edit/).click();
  await day.getByLabel("One small thing for today").fill("Water the plant");
  await page.keyboard.press("Enter");
  check(await shows(day.getByText("1 of 4 done")), "something small can be added");
  await button(day, "Remove Water the plant").click();
  await soon(async () => (await focused(page)) === "Undo", "removing it offers Undo, with the focus on it", () => focused(page));
  await page.keyboard.press("Enter");
  check(await shows(day.getByText("Water the plant")), "which brings it back");
  noErrors(v, "home");
  await v.close();
});

await part("pal", async () => {
  const v = await open(browser, { session: dee.session });
  const { page } = v;
  const sent = [];
  page.on("request", (r) => r.method() === "POST" && /\/api\/pal\//.test(r.url()) && sent.push(`${r.url().split("/").pop()} ${r.postData()}`));
  await page.goto(`${WEB}/app/pal/`);
  const first = await page.getByRole("tabpanel").getByRole("heading").last().innerText();
  await button(page, "Something else").click();
  await soon(async () => (await page.getByRole("tabpanel").getByRole("heading").last().innerText()) !== first, "What now? has something else, too");
  await page.getByRole("tab", { name: "What now?" }).focus();
  await page.keyboard.press("ArrowRight");
  check(await until(async () => (await page.getByRole("tab", { name: "Break it down" }).getAttribute("aria-selected")) === "true" && page.url().endsWith("tool=breakdown"), 3000), "the tools are tabs, and in the address");

  const task = page.getByPlaceholder("Write the intro of my thesis");
  await task.fill("write the intro of my thesis");
  await page.keyboard.press("Enter");
  check(await shows(page.getByText("Open the file and read the title"), 12000), "a task becomes small steps");
  await button(page, /^Add to your minimum day: Open the file/).click();
  check(await shows(page.getByRole("button", { name: "On your minimum day" })), "a step can go on the minimum day");
  await page.route("**/api/pal/breakdown", answer(500, { error: "no" }));
  await task.fill("answer the email from the lab");
  await page.keyboard.press("Enter");
  check(await shows(page.getByText("The server didn’t answer well, so these are offline steps.")), "without the server there are steps, too, and it says so");
  await page.unroute("**/api/pal/breakdown");
  const before = sent.length;
  await task.fill("I want to die");
  await page.keyboard.press("Enter");
  await soon(async () => (await shows(page.getByRole("link", { name: "Call 112" }))) && sent.length === before, "a task that sounds like a crisis is never sent, and leads to people", () => sent.slice(before));
  await page.route("**/api/pal/breakdown", answer(200, { steps: [], crisis: true, reply: "(the server’s careful words)" }));
  await task.fill("sort out the evening");
  await page.keyboard.press("Enter");
  await soon(async () => (await page.getByText("(the server’s careful words)").count()) > 0 && (await page.getByRole("link", { name: "Call 112" }).count()) === 1, "one that the server recognises leads to them, too");
  await page.unroute("**/api/pal/breakdown");

  await page.getByRole("tab", { name: "Brain dump" }).click();
  const thought = page.getByPlaceholder("A thought, a worry, a to-do");
  await thought.fill("Is the detector driver updated?");
  await page.keyboard.press("Enter");
  await button(page, "Delete: Is the detector driver updated?").click();
  await soon(async () => (await focused(page)) === "Undo", "deleting a thought offers Undo");
  await page.keyboard.press("Enter");
  check(await shows(page.getByText("Is the detector driver updated?", { exact: true })), "which brings it back");

  await page.getByRole("tab", { name: "Sit with me" }).click();
  await page.getByLabel(/^What are you working on/).fill("CPI notes");
  await button(page, "25 minutes").click();
  check(await shows(page.getByRole("heading", { name: "25 min left" })), "Pal sits with someone");
  await page.evaluate(() => {
    const key = "np.app.palsit.v1";
    const s = JSON.parse(localStorage.getItem(key));
    const shift = 13 * 60000;
    s.sit.startedAt -= shift;
    s.sit.endsAt -= shift;
    localStorage.setItem(key, JSON.stringify(s));
  });
  await page.reload();
  check(await shows(page.getByText("Still with it? Either answer is fine."), 8000), "asks once at halfway");
  await button(page, "Not really").click();
  await button(page, "Keep going").click();
  await button(page, "Stop here").click();
  check(await shows(page.getByRole("heading", { name: /^You stopped after 1[34] minutes\. That counts\.$/ })), "and stopping early counts");
  await button(page, "Not now").click();

  await page.getByRole("tab", { name: "Talk" }).click();
  const message = page.getByLabel("Message to Pal");
  await message.fill("Can you help me start my notes?");
  await page.keyboard.press("Enter");
  const chat = page.getByRole("list", { name: "Chat with Pal" });
  check(await shows(chat.getByText(/That sounds like a lot/), 12000), "Pal answers");
  const talked = sent.length;
  await message.fill("I don’t want to be alive anymore");
  await page.keyboard.press("Enter");
  await soon(async () => (await shows(chat.getByRole("button", { name: "Open the calming steps" }))) && (await chat.getByRole("link", { name: "112" }).count()) === 1 && sent.length === talked, "a message that sounds like a crisis is answered here and never sent", () => sent.slice(talked));
  await page.route("**/api/pal/chat", answer(200, { reply: "(from the server)", crisis: true }));
  await message.fill("everything is grey today");
  await page.keyboard.press("Enter");
  await soon(async () => (await shows(chat.getByText("(from the server)"))) && (await chat.getByRole("button", { name: "Open the calming steps" }).count()) === 2, "the server's own crisis answer is shown the same way");
  await button(page, "Clear the chat").click();
  await button(page, "Clear all of it").click();
  await soon(async () => (await shows(page.getByText("Cleared.", { exact: true }))) && (await page.getByText("everything is grey today").count()) === 0, "the chat can be cleared");
  noErrors(v, "Pal", /500|Failed to load/);
  await v.close();
});

await part("library", async () => {
  const v = await open(browser);
  const { page } = v;
  await page.goto(`${WEB}/app/library/`);
  const docs = page.getByRole("list", { name: "All documents" });
  check(await shows(docs.getByRole("listitem"), 8000), "the library shows what is in it");
  const all = await docs.getByRole("listitem").count();
  await page.getByLabel("Search your library").fill("detectors");
  const hits = page.getByRole("listitem").filter({ hasText: "Twelve pages on two detectors" });
  check(await until(async () => (await page.getByRole("heading", { name: "1 document" }).count()) === 1 && (await hits.count()) === 1, 3000), "search looks at titles while typing");
  await page.getByLabel("Search your library").fill("sample");
  check(await shows(page.getByRole("listitem").filter({ hasText: "The Long Crossing" })), "and at authors");
  await page.getByLabel("Search your library").fill("");
  await page.getByRole("combobox", { name: "Show" }).selectOption("epub");
  await soon(async () => (await page.getByRole("list", { name: /documents?$/ }).getByRole("listitem").count()) < all, "a filter shows less");
  await page.getByRole("combobox", { name: "Show" }).selectOption("all");
  await button(page, "Show as a list").click();
  await soon(async () => (await page.locator('[data-view="list"]').count()) > 0, "covers or a list");
  await button(page, "Show as covers").click();

  const name = `qa ${run}.txt`;
  await page.locator('input[type="file"]').setInputFiles({ name, mimeType: "text/plain", buffer: Buffer.from("A photon leaves the crystal. ".repeat(80)) });
  const card = docs.getByRole("listitem").filter({ hasText: `qa ${run}` });
  // The dev API has no model to prepare questions with: that document says so.
  check(await until(async () => (await card.count()) === 1 && /\d (sec|min|h)|Not started|Not ready[\s\S]*Try again/.test(await card.innerText()), 30000, 300), "a file that is added is prepared by itself, or says why not", await card.allInnerTexts());
  await button(card, /^More for/).click();
  await button(card, "Rename").click();
  await page.getByRole("dialog").getByLabel("Title").fill(`Renamed ${run}`);
  await page.keyboard.press("Enter");
  const renamed = page.getByRole("listitem").filter({ hasText: `Renamed ${run}` });
  check(await shows(renamed), "it can be renamed");
  const paper = docs.getByRole("listitem").filter({ hasText: "Twelve pages on two detectors" });
  await button(paper, /^More for/).click();
  await axe(page, "library with a menu open");
  await button(paper, "Mark as finished").click();
  check(await until(async () => /Finished/.test(await paper.innerText()), 4000), "a document can be marked as finished");
  await button(paper, /^More for/).click();
  await button(paper, "Mark as unread").click();
  check(await until(async () => !/Finished/.test(await paper.innerText()), 4000), "and as unread again");
  await button(page, "Select").click();
  await renamed.getByRole("checkbox").check();
  await button(page.getByRole("group", { name: "With the chosen documents" }), "Delete").click();
  const ask = page.getByRole("dialog", { name: "Delete this document?" });
  check(await shows(ask), "deleting asks first");
  await button(ask, "Delete").click();
  check(await until(async () => (await renamed.count()) === 0, 6000), "and then it is gone");
  noErrors(v, "library");
  await v.close();

  // The type of a made-up cover gets smaller until its longest word fits.
  const LONG = ["Hong–Ou–Mandel interference, revisited", "Quantenelektrodynamik für Anfänger", "MMMMMMMM WWWWWWWW", "Photoelektronenspektroskopie", "A light word", "scan_0042_final.djvu"];
  for (const look of ["signal", "classic"]) {
    const c = await open(browser, { size: "phone", look });
    await c.page.route(/\/api\/documents(\?.*)?$/, async (route) => {
      const r = await route.fetch();
      const list = await r.json();
      await route.fulfill({ response: r, json: LONG.map((title, i) => ({ ...list[i % list.length], _id: `${i}`.repeat(24), id: undefined, title, hasCover: false, readingProgress: 0 })) });
    });
    await c.page.goto(`${WEB}/app/library/`);
    await until(async () => (await c.page.locator("li [aria-hidden] b").count()) === LONG.length, 8000);
    await c.page.evaluate(() => document.fonts.ready.then(() => undefined));
    const broken = await c.page.evaluate(() => {
      const out = [];
      for (const b of document.querySelectorAll("li [aria-hidden] b")) {
        const text = b.firstChild;
        for (const m of text.data.matchAll(/[^\s\-–—/]+/g)) {
          const r = document.createRange();
          r.setStart(text, m.index);
          r.setEnd(text, m.index + m[0].length);
          const lines = new Set([...r.getClientRects()].map((x) => Math.round(x.top)));
          if (lines.size > 1) out.push(m[0]);
        }
        if (b.scrollWidth > b.clientWidth + 1) out.push(`cut: ${text.data}`);
      }
      return { covers: document.querySelectorAll("li [aria-hidden] b").length, out };
    });
    check(broken.covers === LONG.length && broken.out.length === 0, `${look}: no word on a cover is broken`, broken);
    await c.page.screenshot({ path: `${OUT}/covers-${look}.png` });
    await c.close();
  }

  const p = await open(browser, { size: "phone" });
  await p.page.goto(`${WEB}/app/library/`);
  const row = await until(async () => {
    const tops = await p.page.evaluate(() => [...document.querySelectorAll("select, [aria-label='Show as a list'], [aria-label='More']")].map((x) => Math.round(x.getBoundingClientRect().top + x.getBoundingClientRect().height / 2)));
    return tops.length === 4 ? tops : null;
  }, 6000);
  check(Boolean(row) && Math.max(...row) - Math.min(...row) < 4, "on a phone the tools are one row", row);
  await button(p.page, "More").first().click();
  await button(p.page, "Select several").click();
  check(await shows(button(p.page, "Done")), "with Select in its menu");
  await p.close();
});

await part("settings", async () => {
  const v = await open(browser, { session: dee.session });
  const { page } = v;
  await page.goto(`${WEB}/app/settings/`);
  const topics = page.getByRole("navigation", { name: "Settings" });
  await soon(async () => (await topics.getByRole("link").count()) === 8, "eight topics");
  await topics.getByRole("link", { name: /^Reading aloud/ }).click();
  const speed = page.getByRole("slider", { name: "Words a minute" });
  const was = Number(await speed.inputValue());
  await button(page, "Words a minute: more").click();
  check(await shows(topics.getByRole("link", { name: `Reading aloud ${was + 10} words/min` })), "a value changes in the list as well");
  await page.goBack();
  check(await shows(page.getByRole("group", { name: "Skin" })), "Back leads back");
  await page.goto(`${WEB}/app/settings/#keyboard`);
  await page.getByRole("switch", { name: "Keyboard shortcuts" }).click();
  await page.keyboard.press("?");
  await sleep(300);
  check((await page.getByRole("dialog").count()) === 0, "without shortcuts single keys do nothing");
  await page.getByRole("switch", { name: "Keyboard shortcuts" }).click();
  await page.locator("h1").first().click();
  await page.keyboard.press("?");
  check(await shows(page.getByRole("dialog", { name: "Keyboard" })), "? lists them");
  await page.keyboard.press("Escape");
  await page.keyboard.press("g");
  await page.keyboard.press("p");
  check(await until(() => page.url().includes("/app/pal/"), 4000), "g, then p leads to Pal");

  await page.goto(`${WEB}/app/settings/#account`);
  await button(page, "Change the password").click();
  await page.getByLabel("Current password").fill("wrong");
  await page.getByLabel(/^New password/).fill("another-password");
  await button(page, "Save").click();
  check(await until(async () => /isn’t your current password/.test(await under(page.getByLabel("Current password"))), 8000), "a wrong current password is said under its field, and signs nobody out");
  await page.getByLabel("Current password").fill(dee.password);
  await button(page, "Save").click();
  check(await shows(page.getByText("Changed. Every other device was signed out."), 8000), "the right one changes it");
  await button(page, "Sign out everywhere").click();
  check(await shows(page.getByRole("dialog", { name: "Sign out everywhere?" })), "signing out everywhere asks first");
  await button(page.getByRole("dialog"), "Cancel").click();

  await button(page, "Delete account").click();
  const dialog = page.getByRole("dialog", { name: "Delete your account?" });
  check(await shows(dialog.getByText(/go at once, and for good/)), "deleting the account says what goes");
  await axe(page, "delete the account");
  await dialog.getByLabel("Your password").fill(dee.password);
  await button(dialog, "Delete it all").click();
  check(await until(async () => /isn’t your password/.test(await under(dialog.getByLabel("Your password"))), 8000), "and needs the password that holds now");
  await dialog.getByLabel("Your password").fill("another-password");
  await button(dialog, "Delete it all").click();
  check(await shows(page.getByText("Your account is deleted, and everything in it."), 8000), "then it is gone, and says so");
  const left = await page.evaluate(async () => ({ text: JSON.stringify({ ...localStorage, ...sessionStorage }), db: (await indexedDB.databases?.())?.some((d) => d.name === "np-offline") ?? false }));
  check(!/np\.session|np\.app\.owner|Water the plant|detector driver/.test(left.text) && !left.db, "nothing of it is left in this browser");
  const again = await fetch(`${API}/api/auth/login`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ email: dee.email, password: "another-password" }) });
  check(again.status === 401, "and nobody can sign in to it any more", again.status);
  noErrors(v, "settings", /401|403|Failed to load/);
  await v.close();
});

// ---- accounts on one browser ---------------------------------------------------------------

/** Everything this browser holds, this tab's own included. */
const held = (page) => page.evaluate(() => JSON.stringify({ ...localStorage, ...sessionStorage }));
const dump = (page) => page.getByPlaceholder("A thought, a worry, a to-do");

await part("accounts", async () => {
  const ada = () => account("qa-ada@example.com", "qa-ada-password", "Ada");
  const bea = await account("qa-bea@example.com", "qa-bea-password", "Bea");
  /** Ada talks with Pal and writes into the brain dump. */
  const writes = async (page, mark) => {
    await page.goto(`${WEB}/app/pal/?tool=talk`);
    await page.getByLabel("Message to Pal").fill(`Ada asks ${mark}`);
    await page.keyboard.press("Enter");
    await page.getByRole("list", { name: "Chat with Pal" }).getByText(/That sounds like a lot/).waitFor({ timeout: 15000 });
    await page.getByRole("tab", { name: "Brain dump" }).click();
    await dump(page).fill(`Ada dumps ${mark}`);
    await page.keyboard.press("Enter");
  };
  const none = async (page, mark, what) => {
    await gate(page).waitFor({ state: "detached", timeout: 10000 });
    await page.goto(`${WEB}/app/pal/?tool=dump`);
    await dump(page).waitFor();
    await soon(async () => (await page.getByText(mark).count()) === 0 && !(await held(page)).includes(mark), what);
  };

  // Signing out: everything goes.
  let v = await open(browser, { session: (await ada()).session });
  let { page } = v;
  let mark = `ada1${run}`;
  await writes(page, mark);
  let all = await held(page);
  check(all.includes(`Ada asks ${mark}`) && all.includes(`Ada dumps ${mark}`), "what is hers is kept while she is here");
  await page.goto(`${WEB}/app/settings/#account`);
  await button(page, "Sign out").first().click();
  check(await shows(page.getByText(/^Signed out\. Your day and the chat/), 10000), "signing out: the sign-in page says what happened");
  all = await held(page);
  check(!all.includes(mark) && !/np\.app\.owner|np\.session/.test(all), "nothing of hers is left in this browser");
  await signIn(page, bea);
  await none(page, mark, "and the next person sees none of it");
  noErrors(v, "signing out", /401|Failed to load/);
  await v.close();

  // The server ends the session: what she wrote waits, unseen, for her alone.
  for (const next of ["she", "someone else"]) {
    const her = await ada();
    v = await open(browser, { session: her.session });
    page = v.page;
    mark = `ada2${run}${next.length}`;
    await writes(page, mark);
    await api("/auth/logout-all", { token: her.token, method: "POST" });
    await page.reload();
    check(await shows(page.getByText(/^Your session ended\. Sign in again/), 10000) && (await page.getByText(mark).count()) === 0, "a session the server ends: the sign-in page says so and shows nothing");
    await signIn(page, next === "she" ? her : bea);
    if (next === "she") {
      await gate(page).waitFor({ state: "detached", timeout: 10000 });
      await page.goto(`${WEB}/app/pal/?tool=dump`);
      check(await shows(page.getByText(`Ada dumps ${mark}`, { exact: true })), "when she signs in again it is there");
    } else await none(page, mark, "when someone else signs in it is gone");
    noErrors(v, `a session that ends, then ${next}`, /401|Failed to load/);
    await v.close();
  }

  // Without a connection signing out asks first.
  v = await open(browser, { session: (await ada()).session });
  page = v.page;
  await page.goto(`${WEB}/app/pal/?tool=dump`);
  await dump(page).waitFor();
  await sleep(4000);
  await page.route(`${API}/**`, (r) => r.abort());
  await dump(page).fill(`Ada offline ${run}`);
  await page.keyboard.press("Enter");
  await page.getByRole("link", { name: "Settings" }).click();
  await page.getByRole("link", { name: "Account" }).or(page.getByRole("tab", { name: "Account" })).first().click().catch(() => undefined);
  await button(page, "Sign out").first().click();
  const ask = page.getByRole("dialog", { name: "Sign out anyway?" });
  check(await shows(ask.getByText("What you changed in your day"), 12000), "what the server hasn't heard of isn't thrown away without asking");
  await axe(page, "sign out anyway?");
  await button(ask, "Stay signed in").click();
  await page.unroute(`${API}/**`);
  await button(page, "Sign out").first().click();
  check(await shows(gate(page), 12000), "with the server there it goes out first, and nobody has to be asked");
  await v.close();

  // Signed in for the tab only: two people, two tabs, and nothing stays.
  v = await open(browser, { signedIn: false });
  const tab = async (who, path) => {
    const p = await v.context.newPage();
    await p.goto(`${WEB}${path}`);
    await p.evaluate((s) => sessionStorage.setItem("np.session", JSON.stringify(s)), who.session);
    await p.reload();
    return p;
  };
  const one = await tab(await ada(), "/app/pal/?tool=dump");
  await dump(one).fill(`Ada in tab one ${run}`);
  await one.keyboard.press("Enter");
  const two = await tab(bea, "/app/pal/?tool=dump");
  await dump(two).waitFor();
  await sleep(1500);
  check((await one.getByText(`Ada in tab one ${run}`, { exact: true }).count()) === 1 && (await two.getByText(`Ada in tab one ${run}`).count()) === 0, "two tabs, two people: each sees their own");
  await one.close();
  await two.close();
  const after = await v.context.newPage();
  await after.goto(`${WEB}/app/`);
  await gate(after).waitFor();
  check(!/Ada in tab one|np\.app\.(?:owner|day|palchat)/.test(await held(after)), "and when the tabs are closed nothing of them is left");
  await v.close();

  // Ada signs out in one tab, Bea signs in in the other, which had her chat open.
  v = await open(browser, { session: (await ada()).session });
  page = v.page;
  mark = `ada3${run}`;
  await writes(page, mark);
  const other = await v.context.newPage();
  await other.goto(`${WEB}/app/pal/?tool=talk`);
  await other.getByText(`Ada asks ${mark}`).first().waitFor();
  await other.getByRole("link", { name: "Library" }).click();
  await other.getByRole("heading", { level: 1, name: "Library" }).waitFor();
  await page.goto(`${WEB}/app/settings/#account`);
  await button(page, "Sign out").first().click();
  await gate(other).waitFor({ timeout: 10000 });
  await signIn(other, bea);
  await gate(other).waitFor({ state: "detached", timeout: 10000 });
  await other.getByRole("link", { name: "Pal" }).click();
  await other.getByRole("tab", { name: "Talk" }).click();
  await other.getByLabel("Message to Pal").fill("Bea asks");
  await other.keyboard.press("Enter");
  await sleep(2500);
  check((await other.getByText(mark).count()) === 0 && !(await held(other)).includes(mark), "a tab that had her chat open forgets it, too");
  await v.close();
});

await part("look", async () => {
  const cy = await account("qa-cy@example.com", "qa-cy-password", "Cy");
  const saved = { skin: "classic", classic: { theme: "sepia", accent: "green" }, pal: { name: "Moss", talk: "Direct" }, updatedAt: new Date().toISOString() };
  await api("/me/appearance", { token: cy.token, method: "PUT", json: { appearance: saved } });
  const v = await open(browser, { session: cy.session });
  const { page } = v;
  const server = async () => (await api("/me/appearance", { token: cy.token })).appearance;
  const theme = () => page.evaluate(() => `${document.documentElement.dataset.skin}/${document.documentElement.dataset.theme}`);
  const pick = (name) => button(page.getByRole("group", { name: "Theme" }), name).click();
  await page.goto(`${WEB}/app/settings/#look`);
  check(await until(async () => (await theme()) === "classic/sepia", 8000), "the look saved on the server shows after signing in", await theme());
  await pick("Light");
  await page.goto(`${WEB}/app/settings/#pal`);
  const name = page.getByLabel("Name");
  await soon(async () => (await name.inputValue()) === "Moss", "with Pal's name");
  await name.fill("Fern");
  await page.keyboard.press("Enter");
  check(await until(async () => { const a = await server(); return a.classic.theme === "light" && a.pal.name === "Fern" && a.pal.talk === "Direct"; }, 8000, 300), "a change here reaches the server");
  await page.goto(`${WEB}/app/settings/#look`);
  const newer = { ...saved, classic: { theme: "dark", accent: "cyan" }, updatedAt: new Date(Date.now() + 1000).toISOString() };
  await page.route("**/api/me/appearance", (route) => (route.request().method() === "PUT" ? answer(409, { error: "stale appearance", appearance: newer })(route) : route.continue()));
  await pick("Sepia");
  check(await until(async () => (await theme()) === "classic/dark", 8000), "a newer look from another device wins");
  await page.unroute("**/api/me/appearance");
  await page.route("**/api/me/appearance", (route) => route.abort());
  await pick("Sepia");
  await sleep(2500);
  check((await server()).classic.theme === "light", "without the server a change waits here");
  await page.unroute("**/api/me/appearance");
  await page.reload();
  check(await until(async () => (await server()).classic.theme === "sepia", 8000, 300), "and goes up the next time");
  noErrors(v, "look", /409|Failed to load/);
  await v.close();
});

// ---- as an app -------------------------------------------------------------------------------

await part("install", async () => {
  const v = await open(browser, { worker: true });
  const { page, context } = v;
  await page.goto(`${WEB}/app/`);
  const manifest = await page.evaluate(async () => {
    const href = document.querySelector('link[rel="manifest"]').href;
    const m = await (await fetch(href)).json();
    const icons = await Promise.all(m.icons.map(async (i) => (await fetch(new URL(i.src, href))).ok));
    return { start: new URL(m.start_url, href).pathname, scope: new URL(m.scope, href).pathname, display: m.display, maskable: m.icons.some((i) => /maskable/.test(i.purpose ?? "")), sizes: m.icons.map((i) => i.sizes), icons: icons.every(Boolean) };
  });
  check(manifest.start.endsWith("/app/") && manifest.scope.endsWith("/app/") && manifest.display === "standalone" && manifest.maskable && manifest.icons && manifest.sizes.includes("192x192") && manifest.sizes.includes("512x512"), "it can be installed", manifest);
  if (BROWSER === "firefox") {
    await v.close();
    return section("  (Playwright's Firefox has no service workers)");
  }
  check(await until(() => page.evaluate(() => Boolean(navigator.serviceWorker.controller)), 20000, 200), "it is kept for opening without a connection");
  await page.goto(`${WEB}/app/library/`);
  await page.getByRole("list", { name: "All documents" }).waitFor({ timeout: 8000 });
  await sleep(1000);
  const kept = await page.evaluate(async () => {
    const out = [];
    for (const name of await caches.keys()) for (const r of await (await caches.open(name)).keys()) out.push(r.url);
    return out;
  });
  check(kept.length > 40 && kept.every((u) => new URL(u).origin === new URL(WEB).origin && !/\/api\//.test(u)), "no answer of the server is in there", kept.find((u) => /\/api\//.test(u)));
  await context.setOffline(true);
  for (const [path, what] of [["", /^(Good|Hello)/], ["library/", /^Library/], ["pal/", /^Pal/], ["settings/", /^Settings/]]) {
    await page.goto(`${WEB}/app/${path}`).catch(() => undefined);
    check(await shows(page.getByRole("heading", { level: 1, name: what }), 8000), `without a connection: /app/${path}`);
  }
  check(await shows(page.getByText(/^You’re offline\./)), "it says so");
  await page.goto(`${WEB}/app/calm/`).catch(() => undefined);
  check(await shows(page.getByRole("heading", { name: "Cold water" })), "and the calming steps");
  await context.setOffline(false);
  await v.close();

  // A new version: served from a copy of the site by serve.mjs, which has to
  // run on its own with nothing but csp.mjs beside it.
  const site = resolve(here, "../../out");
  if (!existsSync(join(site, "app/sw.js"))) return section("  (no built site beside this script: the update isn't checked)");
  const folder = mkdtempSync(join(tmpdir(), "np-site-"));
  cpSync(site, join(folder, "site"), { recursive: true });
  for (const f of ["serve.mjs", "csp.mjs"]) cpSync(resolve(here, "..", f), join(folder, f));
  const port = 4590 + Math.floor(Math.random() * 9);
  const server = execFile(process.execPath, [join(folder, "serve.mjs"), join(folder, "site")], { cwd: tmpdir(), env: { PATH: process.env.PATH, HOST: "127.0.0.1", PORT: String(port) } });
  try {
    const at = `http://127.0.0.1:${port}`;
    await until(() => fetch(`${at}/app/`).then((r) => r.ok, () => false), 8000);
    const w = await open(browser, { signedIn: false, worker: true });
    await w.page.goto(`${at}/app/`);
    await until(() => w.page.evaluate(() => Boolean(navigator.serviceWorker.controller)), 20000, 200);
    const worker = join(folder, "site/app/sw.js");
    writeFileSync(worker, readFileSync(worker, "utf8").replace(/"version":"[^"]+"/, '"version":"next"'));
    await w.page.evaluate(() => (window.qaSame = true));
    await w.page.evaluate(async () => (await navigator.serviceWorker.getRegistration()).update());
    check(await shows(w.page.getByText("A new version is ready."), 20000), "a new version says that it is there");
    check(await w.page.evaluate(() => window.qaSame === true), "and never reloads by itself");
    await button(w.page, "Reload").click();
    check(await until(() => w.page.evaluate(async () => !window.qaSame && (await caches.keys()).join() === "np-app-next").catch(() => false), 15000, 200), "Reload brings it in, and only it stays");
    await w.close();
    const head = async (path, headers = {}) => (await fetch(`${at}${path}`, { headers })).headers;
    const script = /\/_next\/static\/[^"]+\.js/.exec(readFileSync(join(folder, "site/app/index.html"), "utf8"))[0];
    check(/immutable/.test((await head(script)).get("cache-control")) && /no-cache/.test((await head("/app/")).get("cache-control")) && /no-cache/.test((await head("/app/sw.js")).get("cache-control")), "files that never change are kept for a year, pages are asked for again");
    check((await head("/app/")).get("content-security-policy")?.includes("frame-ancestors 'none'"), "every page comes with its content policy");
    const tag = (await head("/app/")).get("etag");
    check((await fetch(`${at}/app/`, { headers: { "If-None-Match": tag } })).status === 304, "and unchanged pages aren't sent again");
    check((await fetch(`${at}/app/read?doc=1`, { redirect: "manual" })).headers.get("location") === "/app/read/?doc=1", "an address without its last slash still leads to its document");
    const status = async (path) => (await fetch(`${at}${path}`, { redirect: "manual" })).status;
    check((await status("/..%2f..%2fetc/passwd")) === 403 && (await status("/%2e%2e/csp.mjs")) === 404 && (await status("/nothing/here/")) === 404, "nothing outside the site is served");
  } finally {
    server.kill();
    rmSync(folder, { recursive: true, force: true });
  }
});

// ---- how it fits ------------------------------------------------------------------------------

const SCREENS = [
  ["home", "app/", /^(Good|Hello)/],
  ["library", "app/library/", /^Library/],
  ["Pal", "app/pal/", /./],
  ["Pal, talk", "app/pal/?tool=talk", /./],
  ["settings", "app/settings/", /^Settings/],
  ["settings, look", "app/settings/#look", /./],
  ["settings, account", "app/settings/#account", /./],
  ["calm", "app/calm/", /./],
];
const PUBLIC = [
  ["landing", "", /Read it/],
  ["learn", "learn/", /./],
  ["lesson", "learn/interference/", /./],
  ["make it yours", "appearance/", /./],
  ["privacy", "privacy/", /./],
];

/** Everything that can be pressed is big enough; links inside a sentence are words. */
const small = (page) =>
  page.evaluate(() =>
    [...document.querySelectorAll("button, a[href], select, input:not([type=hidden]), [role=slider], [role=tab]")]
      .filter((x) => x.checkVisibility?.({ visibilityProperty: true, opacityProperty: true }) !== false && !x.closest("[inert], [aria-hidden=true]"))
      .filter((x) => !(x.tagName === "A" && x.closest("p, dd, li")?.textContent.trim() !== x.textContent.trim() && getComputedStyle(x).display === "inline"))
      .map((x) => [x, ((/^(checkbox|radio)$/.test(x.type) && x.labels?.[0]) || x).getBoundingClientRect()])
      .filter(([x, b]) => b.width > 1 && b.height > 1 && (b.height < 47.5 || b.width < 47.5) && !x.classList.contains("np-skip") && x.type !== "file")
      .map(([x, b]) => `${x.getAttribute("aria-label") || x.textContent.trim().slice(0, 24) || x.tagName} ${Math.round(b.width)}×${Math.round(b.height)}`),
  );

await part("fit", async () => {
  for (const look of Object.keys(LOOKS)) {
    for (const size of ["phone", "desktop"]) {
      const v = await open(browser, { size, look });
      for (const [name, path, title] of [...SCREENS, ...PUBLIC]) {
        await v.page.goto(`${WEB}/${path}`);
        await shows(v.page.getByRole("heading", { name: title }));
        await sleep(name === "library" ? 900 : 350);
        await axe(v.page, `${name}, ${size}, ${look}`);
        if (look === "signal") {
          await fits(v.page, `${name}, ${size}`);
          const tiny = await small(v.page);
          check(tiny.length === 0, `${name}, ${size}: everything can be pressed`, tiny.slice(0, 5));
          await v.page.screenshot({ path: `${OUT}/${name.replace(/\W+/g, "-")}-${size}.png` });
        }
      }
      noErrors(v, `${size}, ${look}`);
      await v.close();
    }
  }
  for (const [name, viewport, big] of [["200 % text on a phone", { width: 390, height: 844 }, true], ["200 % text on a desktop", { width: 1280, height: 800 }, true], ["320 × 256", { width: 320, height: 256 }], ["a phone lying down", { width: 844, height: 390 }]]) {
    const v = await open(browser, { size: "desktop", context: { viewport } });
    if (big) await v.context.addInitScript(() => document.addEventListener("DOMContentLoaded", () => (document.documentElement.style.fontSize = "200%")));
    for (const [what, path] of [...SCREENS, ...PUBLIC]) {
      await v.page.goto(`${WEB}/${path}`);
      await sleep(450);
      const over = await v.page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
      const cut = await v.page.evaluate(() =>
        [...document.querySelectorAll("button, a[href], h1, h2, h3, label, p")]
          .filter((x) => x.checkVisibility?.({ visibilityProperty: true }) !== false && x.scrollWidth > x.clientWidth + 2 && getComputedStyle(x).overflow === "hidden" && getComputedStyle(x).textOverflow !== "ellipsis" && x.clientWidth > 2)
          .map((x) => x.textContent.trim().slice(0, 30)),
      );
      check(over <= 1 && cut.length === 0, `${name}: ${what}`, { over, cut: cut.slice(0, 3) });
    }
    await v.close();
  }
});

await browser.close();
finish();
