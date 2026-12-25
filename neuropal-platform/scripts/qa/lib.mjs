// What the web app's checks share: the API, signing in, a stand-in for the
// browser's voices, axe, and the counting of what passed.
//   --web, --api, --out      where the site and the API are, where pictures go
//   --browser chromium|webkit|firefox
//   NP_PLAYWRIGHT=<package.json>   another Playwright than playwright-core
import AxeBuilderModule from "@axe-core/playwright";
import { mkdirSync } from "node:fs";
import { createRequire } from "node:module";

const AxeBuilder = AxeBuilderModule.default ?? AxeBuilderModule;

export const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
};
export const flag = (name) => process.argv.includes(`--${name}`);
export const WEB = arg("web", "http://127.0.0.1:4321").replace(/\/+$/, "");
export const API = arg("api", "http://127.0.0.1:4420").replace(/\/+$/, "");
export const OUT = arg("out", "shots/qa");
export const BROWSER = arg("browser", "chromium");
export const EMAIL = "ryx@example.com";
export const PASSWORD = "neuropal-dev-1";
mkdirSync(OUT, { recursive: true });

const only = (arg("only", "") || "").split(",").filter(Boolean);
export const want = (part) => !only.length || only.includes(part);

const playwright = process.env.NP_PLAYWRIGHT ? createRequire(process.env.NP_PLAYWRIGHT)("playwright") : await import("playwright-core");
export const launch = (opts = {}) => playwright[BROWSER].launch(opts);

// ---- counting -----------------------------------------------------------------------
let failed = 0;
let passed = 0;
export function check(ok, what, detail = "") {
  if (ok) passed += 1;
  else failed += 1;
  console.log(`  ${ok ? "✓" : "✗"} ${what}${!ok && detail !== "" ? `  (${typeof detail === "string" ? detail : JSON.stringify(detail)})` : ""}`);
  return ok;
}
export const section = (title) => console.log(`\n${title}`);
export function finish() {
  console.log(`\n${passed} passed, ${failed} failed (${BROWSER})`);
  process.exit(failed ? 1 : 0);
}
/** Run one part; a crash in it is one failure, and the others still run. */
export async function part(name, fn) {
  if (!want(name)) return;
  section(name);
  try {
    await fn();
  } catch (e) {
    check(false, `${name}: ${String(e.message || e).split("\n").slice(0, 3).join(" ")}`);
  }
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
/** check(), giving a slow page a moment: `ok` and `detail` are asked, not told. */
export async function soon(ok, what, detail) {
  const good = await until(ok, 4000);
  return check(good, what, good || !detail ? "" : await detail());
}
/** Until fn() is truthy; its last value either way. */
export async function until(fn, ms = 8000, every = 80) {
  const end = Date.now() + ms;
  for (;;) {
    const v = await fn();
    if (v || Date.now() > end) return v;
    await sleep(every);
  }
}

// ---- the API --------------------------------------------------------------------------
export async function api(path, { token, method = "GET", json, form } = {}) {
  const headers = { Accept: "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}), ...(json !== undefined ? { "Content-Type": "application/json" } : {}) };
  const r = await fetch(`${API}/api${path}`, { method, headers, body: json !== undefined ? JSON.stringify(json) : form });
  const text = await r.text();
  if (!r.ok) throw new Error(`${method} ${path} → ${r.status} ${text.slice(0, 160)}`);
  try {
    return text ? JSON.parse(text) : null;
  } catch {
    return text;
  }
}

/** One sign-in for the whole run: the login is rate-limited. */
let signedIn = null;
export async function session() {
  if (!signedIn) {
    const r = await until(() => api("/auth/login", { method: "POST", json: { email: EMAIL, password: PASSWORD } }).catch(() => null), 60000, 1000);
    if (!r) throw new Error("The dev API didn't sign the test account in.");
    // (the documents are seeded right after the account)
    await until(async () => (await api("/documents", { token: r.token })).some((d) => d.status === "failed"), 60000, 500);
    signedIn = { token: r.token, base: API, user: r.user };
  }
  return signedIn;
}
/** Another account, made the first time (the dev API's invite code). */
export async function account(email, password, name) {
  const post = async (path, json) => {
    for (let again = 0; ; again += 1) {
      const r = await fetch(`${API}/api/auth/${path}`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(json) });
      const wait = Number(r.headers.get("Retry-After"));
      if (r.status !== 429 || !wait || wait > 900 || again) return r;
      console.log(`  (the server limits sign-ins: waiting ${wait} s)`);
      await sleep((wait + 1) * 1000);
    }
  };
  let r = await post("login", { email, password });
  if (r.status === 401) r = await post("register", { email, password, name, inviteCode: "np-dev" });
  if (!r.ok) throw new Error(`${email}: no session (${r.status})`);
  const { token, user } = await r.json();
  return { email, password, token, session: { token, base: API, user: { id: user?.id, email: user?.email, name: user?.name } } };
}

export async function documents() {
  const { token } = await session();
  const list = await api("/documents", { token });
  return (title) => {
    const d = list.find((x) => x.title.startsWith(title));
    if (!d) throw new Error(`No document called ${title}…`);
    return d._id;
  };
}

// ---- a page of the app, signed in ---------------------------------------------------------
export const LOOKS = {
  signal: { skin: "signal" },
  "signal-light": { skin: "signal", signal: { base: "Concrete" } },
  classic: { skin: "classic", classic: { theme: "dark", accent: "ruby" } },
  "classic-light": { skin: "classic", classic: { theme: "light", accent: "ruby" } },
};
export const SIZES = {
  phone: { viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: BROWSER !== "firefox" },
  tablet: { viewport: { width: 820, height: 1180 }, hasTouch: true },
  desktop: { viewport: { width: 1440, height: 900 } },
};

/**
 * `worker` lets the app's service worker run. Without it the browser is one
 * that has none: what a page asks for past a worker can't be watched or
 * answered by a test.
 * @param {import("playwright-core").Browser} browser
 * @param {{size?: keyof typeof SIZES, look?: keyof typeof LOOKS, kept?: boolean, signedIn?: boolean, session?: object, prefs?: object, reader?: object, context?: object, still?: boolean, voice?: boolean, worker?: boolean}} o
 */
export async function open(browser, o = {}) {
  const context = await browser.newContext({ ...SIZES[o.size || "desktop"], reducedMotion: o.still === false ? "no-preference" : "reduce", ...(o.context || {}) });
  await context.addInitScript(VOICE, { on: o.voice !== false });
  if (!o.worker) await context.addInitScript(() => delete Navigator.prototype.serviceWorker);
  const s = o.signedIn === false ? null : (o.session ?? (await session()));
  await context.addInitScript(
    ({ s, kept, api, look, prefs, reader }) => {
      if (window.top !== window) return;
      // What the content policy stops counts as an error of the page.
      document.addEventListener("securitypolicyviolation", (e) => console.error(`Policy: ${e.effectiveDirective} stopped ${e.blockedURI}`));
      if (localStorage.getItem("qa")) return;
      localStorage.setItem("qa", "1");
      localStorage.setItem("np.apiBase", api);
      if (s) (kept ? localStorage : sessionStorage).setItem(kept ? "np.session.kept" : "np.session", JSON.stringify(s));
      localStorage.setItem("np.appearance.v1", JSON.stringify(look));
      if (prefs) localStorage.setItem("np.app.prefs.v1", JSON.stringify(prefs));
      if (reader) localStorage.setItem("np.app.reader.v1", JSON.stringify(reader));
    },
    { s, kept: o.kept !== false, api: API, look: LOOKS[o.look || "signal"], prefs: o.prefs, reader: o.reader },
  );
  const page = await context.newPage();
  const errors = [];
  page.on("pageerror", (e) => errors.push(String(e)));
  page.on("console", (m) => {
    // A request that fails on purpose is reported by the browser too.
    if (m.type() === "error" && !/Failed to load resource|net::ERR|status of [45]\d\d|due to access control|NetworkError|CORS/i.test(m.text())) errors.push(m.text());
  });
  return { context, page, errors, close: () => context.close() };
}

export async function axe(page, what, opts = {}) {
  let b = new AxeBuilder({ page });
  if (opts.exclude) for (const x of opts.exclude) b = b.exclude(x);
  const { violations } = await b.analyze();
  check(violations.length === 0, `axe: ${what}`, violations.map((v) => `${v.id}: ${v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join(" | ")}`).join("; "));
}

/** No sideways scrolling, nothing cut. */
export async function fits(page, what) {
  const over = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  check(over <= 1, `${what}: no sideways scrolling`, `${over} px too wide`);
}

// ---- voices for a browser that has none -----------------------------------------------------
// It speaks nothing: start, word boundaries and end come on a timer, at 180
// words a minute × rate × window.qaSpeed. window.qaPace is the voice's own
// pace (1 = typical), window.qaBoundaries = false a voice without word events.
function VOICE({ on }) {
  if (window.top !== window || !on) return;
  const voices = [
    { voiceURI: "qa-en", name: "QA Voice", lang: "en-US", localService: true, default: true },
    { voiceURI: "qa-en-2", name: "QA Voice Premium", lang: "en-GB", localService: true, default: false },
    { voiceURI: "qa-it", name: "QA Voce", lang: "it-IT", localService: true, default: false },
  ];
  class Utterance {
    constructor(text) {
      Object.assign(this, { text, rate: 1, pitch: 1, volume: 1, voice: null, lang: "", onstart: null, onend: null, onerror: null, onboundary: null });
    }
  }
  const synth = {
    paused: false,
    now: null,
    queue: [],
    said: [],
    getVoices: () => voices,
    addEventListener() {},
    removeEventListener() {},
    resume() {},
    pause() {},
    speak(u) {
      this.queue.push(u);
      if (!this.now) this.next();
    },
    cancel() {
      clearTimeout(this.timer);
      const u = this.now;
      this.now = null;
      this.queue = [];
      if (u) setTimeout(() => u.onerror?.({ error: "interrupted" }), 0);
    },
    next() {
      const u = (this.now = this.queue.shift() || null);
      if (!u) return;
      this.said.push({ text: u.text, rate: u.rate, lang: u.lang, voice: u.voice?.voiceURI || null });
      const words = [...u.text.matchAll(/\S+/g)];
      const each = 60000 / (180 * (window.qaPace || 1) * u.rate) / (window.qaSpeed || 1);
      const step = (k) => {
        if (this.now !== u) return;
        if (k === 0) u.onstart?.({});
        if (k < words.length) {
          if (window.qaBoundaries !== false) u.onboundary?.({ name: "word", charIndex: words[k].index });
          this.timer = setTimeout(() => step(k + 1), each);
        } else {
          this.now = null;
          u.onend?.({});
          if (!this.now) this.next();
        }
      };
      this.timer = setTimeout(() => step(0), 10);
    },
  };
  Object.defineProperty(window, "speechSynthesis", { value: synth, configurable: true });
  Object.defineProperty(window, "SpeechSynthesisUtterance", { value: Utterance, configurable: true });
  window.qaSaid = () => synth.said;
}
