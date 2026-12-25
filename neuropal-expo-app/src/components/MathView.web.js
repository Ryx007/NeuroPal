import { memo, useEffect, useMemo, useRef, useState } from "react";
import { View } from "react-native";

import { equationHeight, equationPage } from "./mathViewHtml";

/** MathView in the browser: the same page in a frame that may only run its own scripts. */
export const MathView = memo(function MathView({ latex, color, fontSize = 18 }) {
  const [height, setHeight] = useState(64);
  const frame = useRef(null);
  const html = useMemo(() => equationPage(latex, color, fontSize), [latex, color, fontSize]);
  useEffect(() => {
    const onMessage = (e) => {
      if (!frame.current || e.source !== frame.current.contentWindow) return;
      const h = equationHeight(e.data?.npEquationHeight);
      if (h) setHeight(h);
    };
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, []);
  return (
    <View style={{ height }}>
      <iframe ref={frame} srcDoc={html} title="Equation" sandbox="allow-scripts" style={{ border: 0, width: "100%", height: "100%", background: "transparent" }} />
    </View>
  );
});
