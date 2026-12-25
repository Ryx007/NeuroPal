// Stand-ins for the tests: React Native, the phone's storage and files, its
// alarms, and the server. Everything else the tests import is the app's own code.
// Import this first, then `await import("../src/…")`.
import { register } from "node:module";

const SRC = new URL("../src/", import.meta.url).href;
const asModule = (code) => `data:text/javascript,${encodeURIComponent(code)}`;

const RN = asModule(`
const listeners = new Set();
export const AppState = {
  currentState: "active",
  addEventListener(type, fn) { listeners.add(fn); return { remove() { listeners.delete(fn); } }; },
  emit(next) { AppState.currentState = next; for (const fn of [...listeners]) fn(next); },
};
export const Platform = { OS: "android", Version: 35, select: (o) => (o && "android" in o ? o.android : o && o.default) };
export const Linking = { opened: [], openURL: async (u) => void Linking.opened.push(u), openSettings: async () => void Linking.opened.push("settings") };
export const AccessibilityInfo = { announceForAccessibility() {} };
`);
const STORAGE = asModule("export default globalThis.npStorage;"); // set below
const RENDER = asModule("export async function refreshPalWidgets() {} export function palElement() {}"); // the widget's drawing is JSX
const TOAST = asModule("export const shown = []; export default { show(o) { shown.push(o); }, hide() {} };");

// Metro finds "./network" and "../theme/tokens" without their endings; Node needs them.
register(
  asModule(`
const SRC = ${JSON.stringify(SRC)};
export async function resolve(specifier, context, next) {
  if (specifier === "react-native") return { url: ${JSON.stringify(RN)}, shortCircuit: true };
  if (specifier === "@react-native-async-storage/async-storage") return { url: ${JSON.stringify(STORAGE)}, shortCircuit: true };
  if (/(^|\\/)toast$/.test(specifier)) return { url: ${JSON.stringify(TOAST)}, shortCircuit: true };
  if (specifier === "./render" && context.parentURL?.includes("/widgets/")) return { url: ${JSON.stringify(RENDER)}, shortCircuit: true };
  if (context.parentURL?.startsWith(SRC) && /^\\.\\.?\\//.test(specifier) && !/\\.[a-z]+$/.test(specifier)) {
    try { return await next(specifier + ".js", context); } catch { return next(specifier + "/index.js", context); }
  }
  return next(specifier, context);
}`)
);

// ---- the phone's key-value store. `kvFaults` makes single calls fail. ----
export const kv = new Map();
export const kvLog = []; // ["set", key] … in order
export const kvFaults = { get: null, set: null }; // (key) => true to fail
export const AsyncStorage = {
  getItem: async (key) => {
    if (kvFaults.get?.(key)) throw new Error("Row too big to fit into CursorWindow");
    return kv.get(key) ?? null;
  },
  setItem: async (key, value) => {
    kvLog.push(["set", key]);
    if (kvFaults.set?.(key)) throw new Error("database or disk is full");
    kv.set(key, String(value));
  },
  removeItem: async (key) => {
    kvLog.push(["remove", key]);
    kv.delete(key);
  },
  getAllKeys: async () => [...kv.keys()],
  multiRemove: async (keys) => keys.forEach((key) => kv.delete(key)),
};
globalThis.npStorage = AsyncStorage;
export const secure = new Map();

// ---- files ----
export const disk = new Map(); // path → text
export const diskFaults = { write: null, move: null };
const FileSystem = {
  documentDirectory: "file:///data/files/",
  cacheDirectory: "file:///data/cache/",
  makeDirectoryAsync: async () => {},
  readDirectoryAsync: async (dir) => {
    const names = [...disk.keys()].filter((p) => p.startsWith(dir)).map((p) => p.slice(dir.length));
    if (!names.length) throw new Error("No such directory");
    return [...new Set(names.map((n) => n.split("/")[0]))];
  },
  readAsStringAsync: async (path) => {
    if (!disk.has(path)) throw new Error("No such file");
    return disk.get(path);
  },
  writeAsStringAsync: async (path, text) => {
    if (diskFaults.write?.(path)) {
      disk.set(path, String(text).slice(0, 10)); // what a full disk leaves behind
      throw new Error("No space left on device");
    }
    disk.set(path, String(text));
  },
  moveAsync: async ({ from, to }) => {
    if (diskFaults.move?.(from)) throw new Error("killed");
    disk.set(to, disk.get(from));
    disk.delete(from);
  },
  deleteAsync: async (path) => {
    for (const p of [...disk.keys()]) if (p === path || p.startsWith(`${path.replace(/\/$/, "")}/`)) disk.delete(p);
  },
};

// ---- the phone's alarm clock: one entry per scheduled alarm. ----
export const alarmsSet = new Map();
export const notifyState = { granted: true, canAskAgain: true, asked: 0, answer: true, channels: new Map() };
export const Notifications = {
  setNotificationHandler() {},
  AndroidImportance: { MAX: 7, HIGH: 6, DEFAULT: 5 },
  AndroidNotificationVisibility: { PRIVATE: 0, PUBLIC: 1, SECRET: -1 },
  SchedulableTriggerInputTypes: { DATE: "date", DAILY: "daily", WEEKLY: "weekly" },
  setNotificationChannelAsync: async (id, channel) => void notifyState.channels.set(id, channel),
  deleteNotificationChannelAsync: async (id) => void notifyState.channels.delete(id),
  getPermissionsAsync: async () => ({ granted: notifyState.granted, canAskAgain: notifyState.canAskAgain }),
  requestPermissionsAsync: async () => {
    notifyState.asked += 1;
    notifyState.granted = notifyState.answer;
    if (!notifyState.answer) notifyState.canAskAgain = false;
    return { granted: notifyState.granted, canAskAgain: notifyState.canAskAgain };
  },
  scheduleNotificationAsync: async (request) => {
    const identifier = request.identifier ?? `uuid-${alarmsSet.size + 1}-${Math.random()}`;
    if (request.trigger) alarmsSet.set(identifier, { ...request, identifier });
    return identifier;
  },
  cancelScheduledNotificationAsync: async (id) => void alarmsSet.delete(id),
  getAllScheduledNotificationsAsync: async () => [...alarmsSet.values()],
};

const modules = {
  "@react-native-async-storage/async-storage": { default: AsyncStorage },
  "expo-secure-store": {
    getItemAsync: async (k) => secure.get(k) ?? null,
    setItemAsync: async (k, v) => void secure.set(k, String(v)),
    deleteItemAsync: async (k) => void secure.delete(k),
  },
  "expo-file-system/legacy": FileSystem,
  "expo-notifications": Notifications,
  "expo-modules-core": { requireOptionalNativeModule: () => null },
  expo: { requireOptionalNativeModule: (name) => (name === "NpAlarms" ? phoneSays : null), reloadAppAsync: async () => void (phoneSays.restarts += 1) },
};
// modules/np-alarms, as the phone would answer.
export const phoneSays = { exact: true, hours24: true, at: "Europe/Rome", restarts: 0, allowed: () => phoneSays.exact, uses24Hours: () => phoneSays.hours24, zone: () => phoneSays.at, openSettings() {} };
globalThis.require = (id) => {
  if (modules[id]) return modules[id];
  throw new Error(`no stand-in for ${id}`);
};

export const settle = async (turns = 8) => {
  for (let i = 0; i < turns; i += 1) await new Promise((r) => setImmediate(r));
};

// ---- the server: `server.handler(request)` answers { status, data } or throws "offline". ----
// `server.me(host, headers)` answers who the person is there (store/ApiLink.js sameLibrary).
export const server = { requests: [], handler: async () => ({ status: 500, data: {} }), me: null };
process.env.EXPO_PUBLIC_API_BASE_URL ??= "http://np.test";
process.env.EXPO_PUBLIC_USE_MOCK = "false"; // CI sets it for the bundles; these tests want the real path
globalThis.__DEV__ = false;
globalThis.fetch = async (url, init) => {
  if (String(url).endsWith("/api/auth/me") && server.me) {
    const user = await server.me(String(url).replace("/api/auth/me", ""), init?.headers || {});
    return { ok: Boolean(user), status: user ? 200 : 401, json: async () => user };
  }
  if (!String(url).endsWith("/healthz")) throw new Error(`unexpected fetch ${url}`);
  if (server.health) return server.health(String(url));
  return { ok: true, status: 200 };
};
export async function connectServer(apiClient) {
  const { AxiosError } = (await import("axios")).default;
  apiClient.defaults.adapter = async (config) => {
    const auth = config.headers?.get?.("Authorization") ?? null;
    const body = typeof config.data === "string" && config.data ? JSON.parse(config.data) : null;
    const request = { method: String(config.method).toUpperCase(), url: config.url, base: config.baseURL, auth, body };
    server.requests.push(request);
    const answer = await server.handler(request);
    if (answer === "offline") throw new AxiosError("Network Error", "ERR_NETWORK", config, {});
    const response = { status: answer.status ?? 200, statusText: "", data: answer.data, headers: {}, config, request: {} };
    if (response.status < 300) return response;
    throw new AxiosError(`Request failed with status code ${response.status}`, "ERR_BAD_RESPONSE", config, {}, response);
  };
}
