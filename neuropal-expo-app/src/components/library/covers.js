// Covers the server has (a PDF's first page, a book's own), kept as files so that
// they are there at once the next time, and without a connection.
import { Platform } from "react-native";

import { coverPath } from "../../reader/offline";
import { signedInStill } from "../../reader/person";
import { coverRequest } from "../../services/network";

const WIDTH = 320;
const known = new Map(); // key → its address, or null: it has none
const loading = new Map();

export const coverKey = (doc) => `${doc.id} ${doc.ingestFinishedAt || ""}`;
/** The address, null (there is none), or undefined: not looked for yet. */
export const knownCover = (doc) => known.get(coverKey(doc));

async function load(doc, wanted) {
  const { url, headers } = await coverRequest(doc.id, WIDTH);
  if (Platform.OS === "web") {
    const answer = await fetch(url, { headers });
    if (answer.status === 404) return null;
    if (!answer.ok) throw new Error(String(answer.status));
    return URL.createObjectURL(await answer.blob());
  }
  const place = coverPath(doc.id, doc.ingestFinishedAt);
  if (!place) return null;
  const FS = require("expo-file-system/legacy");
  const file = place.folder + place.name;
  if ((await FS.getInfoAsync(file)).exists) return file;
  await FS.makeDirectoryAsync(place.folder, { intermediates: true });
  const { status } = await FS.downloadAsync(url, `${file}.new`, { headers });
  if (status === 200 && wanted()) {
    await FS.moveAsync({ from: `${file}.new`, to: file });
    return file;
  }
  await FS.deleteAsync(`${file}.new`, { idempotent: true });
  if (status === 404 || !wanted()) return null;
  throw new Error(String(status));
}

export function loadCover(doc) {
  const key = coverKey(doc);
  if (!loading.has(key)) {
    const wanted = signedInStill();
    loading.set(
      key,
      load(doc, wanted)
        .then((address) => wanted() && known.set(key, address))
        .catch(() => {}) // no connection: the next time it is shown
        .finally(() => loading.delete(key))
    );
  }
  return loading.get(key);
}

/** After a sign-out: the next account's documents are others. */
export const forgetCovers = () => known.clear();
