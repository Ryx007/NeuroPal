// Where the server is: the one source of truth for its address.
//
// A server can have more than one address, and which one answers depends on
// where the phone is (a public name, a Tailscale name, an address in the home
// network). In order of preference:
//   1. a web PRODUCTION build: '' = the page's own origin. Whatever serves the
//      page also passes /api, /healthz and /katex on, so the bundle has no
//      address in it. (`expo start --web`: the page's host on :4000, because
//      Metro passes nothing on.)
//   2. EXPO_PUBLIC_API_BASE_URL (.env)
//   3. EXPO_PUBLIC_API_FALLBACK_URLS (comma-separated)
// The app starts with the first; a /healthz probe moves it to the first that
// answers and tells everyone through subscribeApi. Expo builds EXPO_PUBLIC_*
// into the bundle: another list needs another build, an address typed in
// Settings doesn't (setApiOverride). A typed address is the only one asked:
// when it is out of reach the app works on the phone alone, it never turns to
// a server the person didn't choose.
//
// While someone is here (keepLibrary), another address of the list takes over
// only if their library answers there as well (one home server under two names).
//
// '' is a LEGITIMATE candidate/host value (same-origin), not "unconfigured"
// — every check below uses `candidates.length` / array position, never
// plain truthiness on a host string, so a same-origin '' is never mistaken
// for "no backend known" (which is instead signalled by `apiConfigured`).

import { Platform } from 'react-native';

const clean = (u) => String(u || '').trim().replace(/\/+$/, '');

// Issue 0 (2026-07-17): the OWNER-SET override ends the
// rebuild-the-APK-when-the-IP-moves cycle. It lives in AsyncStorage and is
// editable from Settings. The baked EXPO_PUBLIC_* values are only the default.
const OVERRIDE_KEY = 'neuropal-api-override';
let apiOverride = null;

function buildCandidates() {
    if (apiOverride) return [clean(apiOverride)];
    const list = [];

    if (Platform.OS === 'web' && typeof window !== 'undefined') {
        if (!__DEV__) {
            // Production web: same origin as the page itself — see the
            // module header. '' is pushed directly (not through the
            // filter(Boolean) below) because empty string is the correct
            // value here, not a missing one.
            list.push('');
        } else if (window.location?.hostname) {
            list.push(`${window.location.protocol}//${window.location.hostname}:4000`);
        }
    }

    const envCandidates = [clean(process.env.EXPO_PUBLIC_API_BASE_URL)];
    for (const u of String(process.env.EXPO_PUBLIC_API_FALLBACK_URLS || '').split(',')) {
        envCandidates.push(clean(u));
    }
    list.push(...envCandidates.filter(Boolean));

    // De-dupe while preserving order. Set (not filter(Boolean)) so a
    // legitimate '' entry survives — Boolean-filtering it out would silently
    // drop the same-origin candidate.
    return [...new Set(list)];
}

let candidates = buildCandidates();

// False when no candidate exists at all — callers surface this as a visible
// configuration error instead of silently falling back to mock data.
export const apiConfigured = candidates.length > 0;

// Live bindings — reassigned when the probe picks a different host. Metro
// compiles `import { baseUrl }` to a property read at use time, so string
// interpolations pick the switch up on the next call; axios instances
// capture baseURL at create() and re-point through subscribeApi instead.
//
// Gated on `candidates.length`, NOT on apiHost's truthiness — apiHost can
// legitimately BE '' (same-origin web) while still fully configured; only
// an EMPTY candidate list means "no backend known at all".
export let apiHost = candidates.length > 0 ? candidates[0] : '';
export let baseUrl = candidates.length > 0 ? `${apiHost}/api/` : '';


// ---- connection status (Settings indicator + axios re-pointing) -----------

const listeners = new Set();

// Mutated in place; subscribers must copy what they keep. `state` is what is
// known ("checking" only until the first answer); a later look leaves it as it
// is and sets `checking`, so nothing that shows "down" blinks.
const status = {
    host: apiHost,
    state: apiConfigured ? 'checking' : 'unconfigured', // checking | ok | down | unconfigured
    checking: apiConfigured,
    checkedAt: null,
    candidates: candidates.map((url) => ({ url, ok: null, ms: null })),
    override: null,
};

export function getApiStatus() {
    return status;
}

// A candidate/host string for DISPLAY (Settings' candidate list, the
// offline banner). Every value this is called with is a real, attempted
// candidate — '' unambiguously means same-origin here (the true
// "nothing configured at all" state has zero candidates and never reaches
// UI that iterates a candidate list).
export function labelForCandidate(url) {
    return url ? String(url).replace(/^https?:\/\//, '') : 'this server';
}

// fn(status) fires after every probe round and after a host switch.
// Returns an unsubscribe function.
export function subscribeApi(fn) {
    listeners.add(fn);
    return () => listeners.delete(fn);
}

function notify() {
    listeners.forEach((fn) => {
        try {
            fn(status);
        } catch (e) {
            // a broken subscriber must not break the others
        }
    });
}

function setHost(host) {
    apiHost = host;
    baseUrl = `${host}/api/`;
    status.host = host;
}

async function probe(url, timeoutMs = 4000) {
    const started = Date.now();
    const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
    const timer = controller ? setTimeout(() => controller.abort(), timeoutMs) : null;
    try {
        const res = await fetch(`${url}/healthz`, { signal: controller?.signal });
        return { ok: res.ok, ms: Date.now() - started };
    } catch (e) {
        return { ok: false, ms: Date.now() - started };
    } finally {
        if (timer) clearTimeout(timer);
    }
}

// Who is here and at which address: { host, userId }, or null.
const LIBRARY_KEY = 'neuropal.library';
let library = null;

/** services/session.js: someone's things are here now (null: nobody's). */
export async function keepLibrary(next) {
    if (next?.host === library?.host && next?.userId === library?.userId) return;
    library = next;
    try {
        if (next) await asyncStorage().setItem(LIBRARY_KEY, JSON.stringify(next));
        else await asyncStorage().removeItem(LIBRARY_KEY);
    } catch (e) {
        // known until the app is closed; the next sign-in or start writes it again
    }
}

// Does the person who is here have their library at `url` too? Only ever asked
// with that address's own session, so an account's token goes nowhere new.
async function sameLibrary(url) {
    const session = (await readSessions())[url];
    const controller = typeof AbortController !== 'undefined' ? new AbortController() : null;
    const timer = controller ? setTimeout(() => controller.abort(), 4000) : null;
    try {
        const res = await fetch(`${url}/api/auth/me`, {
            headers: session ? { Authorization: `Bearer ${session.token}` } : {},
            signal: controller?.signal,
        });
        const me = res.ok ? await res.json() : null;
        return Boolean(me) && String(me.id || me._id || '') === library?.userId;
    } catch (e) {
        return false;
    } finally {
        if (timer) clearTimeout(timer);
    }
}

// Which of the addresses that answered to use; -1 = none.
async function choose(roster, results) {
    const up = roster.map((_, i) => i).filter((i) => results[i].ok);
    const mine = library ? roster.indexOf(library.host) : -1;
    if (mine < 0) return up.length ? up[0] : -1;
    if (results[mine].ok) return mine;
    for (const i of up) if (await sameLibrary(roster[i])) return i; // eslint-disable-line no-await-in-loop
    return -1;
}

let inFlight = null;

// Probe every candidate in parallel and switch to the first healthy one in
// PREFERENCE order (not fastest — the MagicDNS name must win over the LAN IP
// whenever both answer, or devices would pin to an address that dies the
// moment they leave the house). Never throws; concurrent calls coalesce.
export function recheckApi() {
    if (candidates.length === 0) return Promise.resolve(status);
    if (inFlight) return inFlight;
    const roster = candidates;
    status.checking = true;
    notify();
    const mine = Promise.all(roster.map((u) => probe(u))).then(async (results) => {
        const winnerIdx = roster === candidates ? await choose(roster, results) : -1;
        // The address was changed meanwhile: these answers are about the old
        // list and must not switch back to it. The new list has its own probe.
        if (roster !== candidates) return status;
        inFlight = null;
        status.candidates = roster.map((url, i) => ({
            url,
            ok: results[i].ok,
            ms: results[i].ok ? results[i].ms : null,
        }));
        // Index-based: a winning same-origin ('') candidate is falsy.
        if (winnerIdx >= 0 && roster[winnerIdx] !== apiHost) setHost(roster[winnerIdx]);
        status.state = winnerIdx >= 0 ? 'ok' : 'down';
        status.checking = false;
        status.checkedAt = Date.now();
        notify();
        return status;
    });
    inFlight = mine;
    return mine;
}

// ---- runtime override (Issue 0) --------------------------------------------

export function getApiOverride() {
    return apiOverride;
}

// Set (or clear with null/'') the owner's backend address. Persisted, applied
// to the live bindings IMMEDIATELY so the next request uses it, then probed.
export async function setApiOverride(url) {
    const AsyncStorage = require('@react-native-async-storage/async-storage').default;
    const next = clean(url) || null;
    apiOverride = next;
    status.override = next;
    try {
        if (next) await AsyncStorage.setItem(OVERRIDE_KEY, next);
        else await AsyncStorage.removeItem(OVERRIDE_KEY);
    } catch (e) {
        // storage failure → override still applies for this session
    }
    candidates = buildCandidates();
    inFlight = null; // a probe of the old list says nothing about this one
    status.state = candidates.length > 0 ? 'checking' : 'unconfigured';
    if (next) setHost(next);
    else if (candidates.length > 0) setHost(candidates[0]);
    notify();
    return recheckApi();
}

// Load the persisted override at startup, then run the first resolution.
// Until both land the app talks to candidates[0] (the baked preference).
// `apiReady` resolves once the override is known, so the session code never
// asks for the session of a host that is about to change.
export const apiReady = (async () => {
    try {
        const AsyncStorage = require('@react-native-async-storage/async-storage').default;
        const stored = await AsyncStorage.getItem(OVERRIDE_KEY);
        if (stored) {
            apiOverride = clean(stored);
            status.override = apiOverride;
            candidates = buildCandidates();
            setHost(apiOverride);
        }
        library = JSON.parse((await AsyncStorage.getItem(LIBRARY_KEY)) || 'null');
        if (library && candidates.includes(library.host)) setHost(library.host);
    } catch (e) {
        // no storage (tests/SSR) — baked candidates only
    }
    if (candidates.length > 0) recheckApi();
})();

// ---- sessions ---------------------------------------------------------------
//
// A session belongs to the server that issued it: { [host]: { token, userId } }.
// It is stored under the address the sign-in went to and only ever sent there,
// so after "Change server" (or a fallback address taking over) the other host
// gets no token and asks for its own sign-in; switching back finds the old
// session intact.
//
// Native: expo-secure-store (Android Keystore / iOS Keychain), so tokens are
// encrypted at rest and never restored from a backup onto another phone.
// Web: localStorage via AsyncStorage (no keystore in a browser).

const SESSIONS_KEY = 'neuropal.sessions.v3';
const OLD_RECORD_KEY = 'neuropal.session.v2'; // up to 0.4.0: one session, { host, token }
// Set by a sign-out (or the server ending the session), cleared by the next
// sign-in: after a sign-out the app no longer opens offline without one.
const SIGNED_OUT_KEY = 'neuropal.signed-out';
const MAX_SESSIONS = 4; // a keystore entry holds about 2 KB

function asyncStorage() {
    return require('@react-native-async-storage/async-storage').default;
}

function keystore() {
    if (Platform.OS !== 'web') {
        try {
            const ss = require('expo-secure-store');
            return { get: ss.getItemAsync, set: ss.setItemAsync, remove: ss.deleteItemAsync };
        } catch (e) {
            // no keystore in this build: plain storage below
        }
    }
    const kv = asyncStorage();
    return { get: (k) => kv.getItem(k), set: (k, v) => kv.setItem(k, v), remove: (k) => kv.removeItem(k) };
}

/** "https://host/api/" → "https://host" (a request's own address, not the current one). */
export const hostOf = (base) => clean(String(base ?? '').replace(/\/api\/?$/, ''));

let sessions = null; // read once, then kept here
function readSessions() {
    sessions ??= (async () => {
        const ks = keystore();
        try {
            const raw = await ks.get(SESSIONS_KEY);
            if (raw) return JSON.parse(raw) || {};
        } catch (e) {
            return {};
        }
        try {
            const old = JSON.parse((await ks.get(OLD_RECORD_KEY)) || 'null');
            if (old && typeof old.token === 'string' && typeof old.host === 'string') return { [old.host]: { token: old.token, userId: null } };
        } catch (e) {
            // nothing readable: sign in again
        }
        return {};
    })();
    return sessions;
}

async function writeSessions(next) {
    sessions = Promise.resolve(next);
    const ks = keystore();
    if (Object.keys(next).length) await ks.set(SESSIONS_KEY, JSON.stringify(next));
    else await ks.remove(SESSIONS_KEY);
    await ks.remove(OLD_RECORD_KEY);
}

/** The session with one server (the active one unless said): { token, userId } or null. */
export async function getSession(host) {
    await apiReady.catch(() => {});
    const all = await readSessions();
    return all[clean(host ?? apiHost)] || null;
}

export async function hasAnySession() {
    return Object.keys(await readSessions()).length > 0;
}

/** Keep a session from the server at `host`: where the request that brought it went. */
export async function saveSession({ host, token, userId = null }) {
    if (!token) return;
    const all = { ...(await readSessions()) };
    const key = clean(host);
    delete all[key]; // newest last
    all[key] = { token: String(token), userId: userId ? String(userId) : null };
    while (Object.keys(all).length > MAX_SESSIONS) delete all[Object.keys(all)[0]];
    await writeSessions(all);
}

/** End the session with one server (sign-out, or it said 401). The others stay. */
export async function clearSession(host) {
    await apiReady.catch(() => {});
    const key = clean(host ?? apiHost);
    const all = { ...(await readSessions()) };
    if (all[key]) {
        delete all[key];
        await writeSessions(all);
    }
    if (key !== clean(apiHost)) return;
    try {
        await asyncStorage().setItem(SIGNED_OUT_KEY, '1');
    } catch (e) {
        // best effort
    }
}

/**
 * `Authorization` for a request to `base` (an axios baseURL; the active server
 * unless said): only the session that server issued.
 */
export async function getHeaders(base = baseUrl) {
    try {
        const session = await getSession(hostOf(base));
        return session ? { Authorization: `Bearer ${session.token}` } : {};
    } catch (e) {
        return {};
    }
}

// The token a request went out with ('' without one), and the session we hold NOW
// with the server it went to.
async function sessionsOf(config) {
    const h = config?.headers;
    const raw = (h && (typeof h.get === 'function' ? h.get('Authorization') : h.Authorization || h.authorization)) || '';
    return [String(raw).replace(/^Bearer\s+/i, ''), await getSession(hostOf(config?.baseURL ?? baseUrl))];
}

// Does a 401 end the session we hold NOW with the server that said it? Not when
// the request went out with an older token, or with none while we have one (a
// request that left just before a sign-in finished): that answer is stale, and
// acting on it would throw away the fresh session.
export async function isCurrentSession401(error) {
    const [sent, current] = await sessionsOf(error?.config);
    return !current || sent === current.token;
}

// Is an answer still about whoever is here? Not when somebody signed in or out
// while it was on its way.
export async function isCurrentSession(config) {
    const [sent, current] = await sessionsOf(config);
    return sent === (current?.token ?? '');
}

export async function forgetSignOut() {
    try {
        await asyncStorage().removeItem(SIGNED_OUT_KEY);
    } catch (e) {
        // the flag only decides whether the app may open offline
    }
}

// True after a sign-out until the next sign-in.
export async function wasSignedOut() {
    try {
        return (await asyncStorage().getItem(SIGNED_OUT_KEY)) === '1';
    } catch (e) {
        return false;
    }
}

// ---- "this server wants you to sign in again" -------------------------------
// Any API client that gets a 401 calls notifyUnauthorized() with the server that
// said it; services/session.js listens. A plain event (not a Redux import) keeps
// the HTTP layer free of a store dependency.
const unauthorizedListeners = new Set();

export function onUnauthorized(fn) {
    unauthorizedListeners.add(fn);
    return () => unauthorizedListeners.delete(fn);
}

export function notifyUnauthorized(host) {
    unauthorizedListeners.forEach((fn) => {
        try {
            fn(host);
        } catch (e) {
            // one broken listener must not break the others
        }
    });
}
