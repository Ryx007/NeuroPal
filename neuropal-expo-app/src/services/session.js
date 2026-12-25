// Who is here: the sign-in, the start of the app, and what they mean for what is
// on this phone (store/persist.js keeps every account's things apart).
//
// At the start the app opens at once with what it knows: a stored session, or a
// home server that never asked for one. The server is asked behind it, and only
// its own "no" (401) brings the sign-in; a server that is down or far away signs
// nobody out. Only a new phone waits for the first answer.
import { USE_MOCK, apiClient, clearDocTickets, describeNetworkError } from "./network";
import { apiHost, apiReady, clearSession, forgetSignOut, getApiStatus, getSession, hostOf, isCurrentSession, isCurrentSession401, keepLibrary, onUnauthorized, recheckApi, saveSession, subscribeApi, wasSignedOut } from "../store/ApiLink";
import { allHere } from "../store/reducer";
import { hydrateUser, resetAuth, updateLogin } from "../store/slices/authSlice";
import { forgetShared } from "../utils/shareFile";

// The built-in user of a single-user server (LOCAL_MODE): there is no account.
export const HOME_SERVER_USER = "local@neuropal.app";
const ASK_TIMEOUT_MS = 9000;

let store = null;
let phone = null;

const idOf = (user) => String(user?.id || user?._id || "");

// The server said who this is. Their things are open before any screen or any
// sync hears of it.
async function enter(user) {
  await phone.use(idOf(user), { homeServer: user.email === HOME_SERVER_USER });
  await keepLibrary({ host: apiHost, userId: idOf(user) });
  await forgetSignOut();
  store.dispatch(hydrateUser(user));
}

let asking = null; // { host, answer }

/** Asks the server who this is. `first`: nothing is known yet, so any answer decides. */
function whoAmI({ first = false } = {}) {
  const host = apiHost;
  // A question to an address the app has left meanwhile answers nothing here.
  if (asking?.host === host) return asking.answer;
  const mine = { host };
  asking = mine;
  mine.answer = (async () => {
    try {
      const response = await apiClient.get("auth/me", { timeout: ASK_TIMEOUT_MS });
      if (host !== apiHost || !(await isCurrentSession(response.config))) return; // somebody signed in or out meanwhile
      const me = response.data;
      if (!idOf(me)) throw new Error("The answer wasn't from NeuroPal"); // a proxy's page
      if (me.token) await saveSession({ host: hostOf(response.config.baseURL), token: me.token, userId: idOf(me) });
      await enter(me);
    } catch (error) {
      const status = error?.response?.status;
      // A 401 for the session held now goes through onUnauthorized below, as
      // everywhere (sign-in calls are left out there, so say it here).
      if (status === 401) {
        if (await isCurrentSession401(error).catch(() => true)) await signedOutBy(hostOf(error.config?.baseURL));
      } else if (first && host === apiHost) {
        // Nothing NeuroPal at this address: the sign-in lets it be changed. No
        // answer at all: the app works on the phone alone, unless someone
        // signed out here.
        store.dispatch(updateLogin(status !== 404 && !(await wasSignedOut())));
      }
    } finally {
      if (asking === mine) asking = null;
    }
  })();
  return mine.answer;
}

async function signedOutBy(host) {
  await clearSession(host);
  clearDocTickets();
  if (host !== apiHost) return;
  await keepLibrary(null);
  store.dispatch(resetAuth());
}

async function boot() {
  await apiReady;
  const session = await getSession();
  if (session?.userId && session.userId !== phone.who()) await phone.use(session.userId);
  if (session || (phone.who() && !(await wasSignedOut()))) {
    store.dispatch(updateLogin(true));
    whoAmI();
  } else if (await wasSignedOut()) {
    store.dispatch(updateLogin(false));
  } else {
    await whoAmI({ first: true });
  }
}

/** After the app's own data is read (AppProviders). */
export function startSession(theStore, thePhone) {
  store = theStore;
  phone = thePhone;
  if (USE_MOCK) {
    store.dispatch(hydrateUser({ id: "mock-user", name: "Mock", email: "mock@neuropal.app" }));
    return;
  }
  onUnauthorized(signedOutBy);
  // Opened without a connection: who this is, once the server answers.
  let up = getApiStatus().state;
  subscribeApi((s) => {
    if (s.state === "ok" && up !== "ok" && store.getState().auth.loggedIn === true && !store.getState().auth.email) whoAmI();
    up = s.state;
  });
  boot();
}

/** Another server address: its own accounts, its own session. */
export async function enterServer() {
  store.dispatch(updateLogin(null));
  const session = await getSession();
  if (session?.userId) await phone.use(session.userId);
  await whoAmI({ first: true });
}

// Which field a refusal is about, so the words can stand under it.
function fieldOf(endpoint, error) {
  const status = error?.response?.status;
  const said = String(error?.response?.data?.error || "");
  if (endpoint === "auth/password") return status === 401 ? "currentPassword" : "newPassword";
  if (status === 401 || (endpoint === "auth/delete-account" && (status === 403 || status === 400))) return "password";
  if (status === 403 && /invite/i.test(said)) return "inviteCode";
  if (status === 409 || /email address/i.test(said)) return "email";
  if (status === 400 && /password/i.test(said)) return "password";
  return null;
}

async function ask(endpoint, body) {
  try {
    return await apiClient.post(endpoint, body);
  } catch (error) {
    if (!error?.response) recheckApi(); // the next try can use another address
    throw Object.assign(new Error(describeNetworkError(error)), { field: error?.response ? fieldOf(endpoint, error) : null, offline: !error?.response });
  }
}

/** Sign in or create an account. Throws an Error with words for the person. */
export async function signIn({ email, password, name, inviteCode, create = false }) {
  const body = create ? { email, password, name: name || undefined, inviteCode: inviteCode || undefined } : { email, password };
  const response = await ask(create ? "auth/register" : "auth/login", body);
  const { token, user } = response.data || {};
  if (!token || !idOf(user)) throw new Error("The server sent no session. Try again.");
  // Where the request went, not where the app points now: the address may have
  // changed while this was on its way.
  const host = hostOf(response.config.baseURL);
  await saveSession({ host, token, userId: idOf(user) });
  if (host !== apiHost) throw new Error("The server changed while you were signing in. Sign in again.");
  await enter(user);
}

/** This device, or `everywhere`: every session of the account ends. */
export async function signOut({ everywhere = false } = {}) {
  if (everywhere) await ask("auth/logout-all", {});
  await phone.flush();
  await signedOutBy(apiHost);
}

/** For good: on the server first, then everything of it on this phone. */
export async function deleteAccount({ password }) {
  const response = await ask("auth/delete-account", { password });
  if (!response.data?.deleted) throw new Error("The server didn’t confirm it. Your account is still there.");
  await phone.forget();
  await forgetShared().catch(() => {});
  await signedOutBy(hostOf(response.config.baseURL));
  store.dispatch(allHere());
}

export async function changePassword({ currentPassword, newPassword }) {
  const response = await ask("auth/password", { currentPassword, newPassword });
  if (!response.data?.token) throw new Error("The server sent no new session. Sign in again.");
  await saveSession({ host: hostOf(response.config.baseURL), token: response.data.token, userId: store.getState().auth.userId });
  clearDocTickets();
}
