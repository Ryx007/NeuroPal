import { Platform } from "react-native";

// One JSON value per file, for what is too big for the phone's key-value store
// (Android can't read an entry over 2 MB back): handwritten notes, the reader's
// documents.
//
//   const notes = fileStore("notes");
//   await notes.write("n-1", value);   await notes.read("n-1");
//   await notes.ids();                 await notes.remove("n-1");
//   await notes.setAside("n-1");       keeps the file under another name
//   await notes.clear();               all of them, the ones set aside too
//
// A value goes to a new file that then takes the old one's name, so a full disk
// or a killed app leaves the old value whole. In a browser (no files) the same
// calls keep one entry per item in the browser's own storage.

const ROOT = "np";
const ENDING = ".json";

function assertName(name) {
  if (!/^[A-Za-z0-9._@-]{1,120}$/.test(String(name))) throw new Error(`Not a file name: ${name}`);
  return String(name);
}

function onDisk(folder) {
  const FS = require("expo-file-system/legacy");
  const dir = `${FS.documentDirectory}${ROOT}/${folder}/`;
  let made = null;
  const ready = () => {
    made ??= FS.makeDirectoryAsync(dir, { intermediates: true }).catch((e) => {
      made = null;
      throw e;
    });
    return made;
  };
  return {
    async names() {
      try {
        return await FS.readDirectoryAsync(dir);
      } catch {
        return []; // not made yet
      }
    },
    get: (name) => FS.readAsStringAsync(dir + name),
    async set(name, text) {
      await ready();
      const fresh = `${dir}${name}.new`;
      await FS.writeAsStringAsync(fresh, text);
      await FS.moveAsync({ from: fresh, to: dir + name });
    },
    rename: (from, to) => FS.moveAsync({ from: dir + from, to: dir + to }),
    remove: (name) => FS.deleteAsync(dir + name, { idempotent: true }),
    async clear() {
      await FS.deleteAsync(dir, { idempotent: true });
      made = null;
    },
  };
}

function inBrowser(folder) {
  const kv = require("@react-native-async-storage/async-storage").default;
  const prefix = `${ROOT}.file/${folder}/`;
  const keys = async () => (await kv.getAllKeys()).filter((k) => k.startsWith(prefix));
  return {
    names: async () => (await keys()).map((k) => k.slice(prefix.length)),
    async get(name) {
      const text = await kv.getItem(prefix + name);
      if (text === null) throw new Error("No such file");
      return text;
    },
    set: (name, text) => kv.setItem(prefix + name, text),
    async rename(from, to) {
      const text = await kv.getItem(prefix + from);
      if (text !== null) await kv.setItem(prefix + to, text);
      await kv.removeItem(prefix + from);
    },
    remove: (name) => kv.removeItem(prefix + name),
    clear: async () => kv.multiRemove(await keys()),
  };
}

export function fileStore(folder) {
  const files = Platform.OS === "web" ? inBrowser(assertName(folder)) : onDisk(assertName(folder));
  // One change per item at a time, in the order they were asked for.
  const lines = new Map();
  const inLine = (id, work) => {
    const mine = (lines.get(id) || Promise.resolve()).catch(() => {}).then(work);
    lines.set(id, mine);
    return mine.finally(() => {
      if (lines.get(id) === mine) lines.delete(id);
    });
  };
  const nameOf = (id) => assertName(id) + ENDING;

  return {
    async ids() {
      return (await files.names()).filter((n) => n.endsWith(ENDING)).map((n) => n.slice(0, -ENDING.length));
    },
    read: async (id) => JSON.parse(await files.get(nameOf(id))),
    write: async (id, value) => {
      const text = JSON.stringify(value);
      return inLine(id, () => files.set(nameOf(id), text));
    },
    remove: (id) => inLine(id, () => files.remove(nameOf(id))),
    setAside: (id) => inLine(id, () => files.rename(nameOf(id), `${nameOf(id)}.unreadable`)),
    async clear() {
      await Promise.allSettled(lines.values());
      await files.clear();
    },
  };
}
