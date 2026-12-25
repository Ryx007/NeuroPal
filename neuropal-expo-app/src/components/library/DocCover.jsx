import { memo, useEffect, useState } from "react";
import { Image } from "react-native";

import { authorOf } from "../../reader/words";
import { Cover } from "../Cover";
import { coverKey, knownCover, loadCover } from "./covers";

/** A document's cover: the server's picture where it has one, else the drawn one (Cover). */
export const DocCover = memo(function DocCover({ doc, width, style }) {
  const [, again] = useState(0);
  const address = doc.hasCover ? knownCover(doc) : null;
  const wanted = address === undefined;
  const key = coverKey(doc);
  useEffect(() => {
    if (!wanted) return undefined;
    let here = true;
    loadCover(doc).then(() => here && again((n) => n + 1));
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
      picture={address ? <Image source={{ uri: address }} resizeMode="cover" fadeDuration={120} style={{ width: "100%", height: "100%" }} /> : null}
    />
  );
});
