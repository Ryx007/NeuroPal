import { memo, useMemo, useState } from "react";
import { WebView } from "react-native-webview";

import { equationHeight, equationPage } from "./mathViewHtml";

// A set equation in a note or an answer, drawn by KaTeX in a small web view.
// (In the reader the page draws them itself.) MathView.web.js is the browser's.

const EVERY = ["*"];
const onlyOurs = ({ url }) => url === "about:blank";

export const MathView = memo(function MathView({ latex, color, fontSize = 18 }) {
  const [height, setHeight] = useState(64);
  const source = useMemo(() => ({ html: equationPage(latex, color, fontSize) }), [latex, color, fontSize]);
  return (
    <WebView
      source={source}
      onMessage={(e) => {
        const h = equationHeight(e.nativeEvent.data);
        if (h) setHeight(h);
      }}
      originWhitelist={EVERY}
      onShouldStartLoadWithRequest={onlyOurs}
      setSupportMultipleWindows={false}
      allowFileAccess={false}
      domStorageEnabled={false}
      scrollEnabled={false}
      style={{ height, backgroundColor: "transparent" }}
      containerStyle={{ backgroundColor: "transparent" }}
    />
  );
});
