import { useEffect, useRef, useState } from "react";
import { StyleSheet } from "react-native";
import { WebView } from "react-native-webview";

import { READER_PAGE_HTML } from "../../reader-core/page";

// The shared reading page (packages/reader/page) in a web view: it draws the
// text, turns pages, selects and highlights. Commands go in, events come out;
// everything else is the session's.
//
// A book is somebody else's web page, so there are three walls. The page itself
// lets nothing of a book run and nothing load another page (its policy and the
// frames' sandbox). The web view has no files, no storage, no other windows. And
// no address is ever opened in it: the library asks onShouldStartLoadWithRequest
// and lets a load through when JavaScript doesn't answer in 250 ms, so the third
// wall may not be the only one, and `originWhitelist` must be "*": what isn't on
// that list the library hands to the browser.

const PAGE = { html: READER_PAGE_HTML };
const EVERY = ["*"];
const onlyOurs = ({ url }) => url === "about:blank";

export function ReaderPage({ session, colour }) {
  const view = useRef(null);
  const [life, setLife] = useState(0); // counts up when the page's process ended
  const ends = useRef([]);

  useEffect(() => () => session.detach(), [session]);

  // Several commands of one moment go in together.
  const waiting = useRef([]);
  const send = (command) => {
    waiting.current.push(command);
    if (waiting.current.length > 1) return;
    queueMicrotask(() => {
      const list = JSON.stringify(waiting.current);
      waiting.current = [];
      view.current?.injectJavaScript(`npReceive(${JSON.stringify(list)});true;`);
    });
  };

  const onMessage = (e) => {
    const m = JSON.parse(e.nativeEvent.data);
    if (m.type === "hello") session.attach(send);
    else session.onPage(m);
  };

  // Android ends it when memory is short: a new one opens at the place. One that
  // keeps ending gets longer and longer to rest.
  const ended = () => {
    session.detach();
    const now = Date.now();
    ends.current = [...ends.current.filter((t) => now - t < 60000), now];
    setTimeout(() => setLife((n) => n + 1), 200 * 2 ** ends.current.length);
  };

  return (
    <WebView
      key={life}
      ref={view}
      source={PAGE}
      onMessage={onMessage}
      onRenderProcessGone={ended}
      onContentProcessDidTerminate={ended}
      originWhitelist={EVERY}
      onShouldStartLoadWithRequest={onlyOurs}
      setSupportMultipleWindows={false}
      allowFileAccess={false}
      domStorageEnabled={false}
      geolocationEnabled={false}
      saveFormDataDisabled
      sharedCookiesEnabled={false}
      thirdPartyCookiesEnabled={false}
      webviewDebuggingEnabled={__DEV__}
      androidLayerType="hardware"
      textZoom={100} // the type size is the reader's own
      setBuiltInZoomControls={false}
      scalesPageToFit={false}
      overScrollMode="never"
      bounces={false}
      showsHorizontalScrollIndicator={false}
      showsVerticalScrollIndicator={false}
      style={[StyleSheet.absoluteFill, { backgroundColor: colour }]}
    />
  );
}
