import { memo, useEffect, useState } from "react";
import { Image, Platform } from "react-native";

import { coverPath } from "../../reader/offline";
import { coverRequest } from "../../services/network";
import { authorOf } from "../../reader/words";
import { Cover } from "../Cover";

// A document's cover: the server's picture where it has one (kept as a file, so
// it is there at once the next time and without a connection), else the drawn
// one (Cover).
//
//   <DocCover doc={doc} width={96} />

const WIDTH = 320;
const known = new Map(); // `${id} ${stamp}` → its address, or null: it has none
const loading = new Map();
const keyOf = (doc) => `${doc.id} ${doc.ingestFinishedAt || ""}`;

async function load(doc) {
  const place = coverPath(doc.id, doc.ingestFinishedAt);
  if (Platform.OS === "web") {
    const { url, headers } = await coverRequest(doc.id, WIDTH);
    const answer = await fetch(url, { headers });
    if (answer.status === 404) return null;
    if (!answer.ok) throw new Error(String(answer.status));
    return URL.createObjectURL(await answer.blob());
  }
  if (!place) return null;
  const FS = require("expo-file-system/legacy");
  const file = place.folder + place.name;
  if ((await FS.getInfoAsync(file)).exists) return file;
  await FS.makeDirectoryAsync(place.folder, { intermediates: true });
  const { url, headers } = await coverRequest(doc.id, WIDTH);
  const { status } = await FS.downloadAsync(url, `${file}.new`, { headers });
  if (status === 200) {
    await FS.moveAsync({ from: `${file}.new`, to: file });
    return file;
  }
  await FS.deleteAsync(`${file}.new`, { idempotent: true });
  if (status === 404) return null;
  throw new Error(String(status));
}

function coverOf(doc) {
  const key = keyOf(doc);
  if (!loading.has(key)) {
    loading.set(
      key,
      load(doc)
        .then((uri) => known.set(key, uri))
        .catch(() => {}) // no connection: the next time it is shown
        .finally(() => loading.delete(key))
    );
  }
  return loading.get(key);
}

/** After a sign-out: the next account's documents are others. */
export function forgetCovers() {
  known.clear();
}

export const DocCover = memo(function DocCover({ doc, width, style }) {
  const key = keyOf(doc);
  const [, again] = useState(0);
  const uri = doc.hasCover ? known.get(key) : null;
  const wanted = doc.hasCover && uri === undefined;
  useEffect(() => {
    if (!wanted) return undefined;
    let here = true;
    coverOf(doc).then(() => here && again((n) => n + 1));
    return () => {
      here = false;
    };
  }, [wanted, key]); // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <Cover
      title={doc.title}
      author={authorOf(doc)}
      width={width}
      style={style}
      picture={uri ? <Image source={{ uri }} resizeMode="cover" fadeDuration={120} style={{ width: "100%", height: "100%" }} /> : null}
    />
  );
});
