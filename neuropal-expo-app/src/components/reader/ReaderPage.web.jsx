import { useEffect, useRef } from "react";

import { READER_PAGE_HTML } from "../../reader-core/page";

// The reading page in the browser build: the same page in a frame of its own,
// with the web view's bridge made of messages. (ReaderPage.jsx says what it is.)
const BRIDGE = `<script>window.ReactNativeWebView={postMessage:function(s){parent.postMessage({npPage:s},"*")}};addEventListener("message",function(e){if(e.source===parent&&e.data&&e.data.npSend)npReceive(e.data.npSend)})</script>`;
const PAGE = READER_PAGE_HTML.replace("<body>", `<body>${BRIDGE}`);

export function ReaderPage({ session, colour }) {
  const frame = useRef(null);
  useEffect(() => {
    const send = (command) => frame.current?.contentWindow?.postMessage({ npSend: [command] }, "*");
    const onMessage = (e) => {
      if (e.source !== frame.current?.contentWindow || typeof e.data?.npPage !== "string") return;
      const m = JSON.parse(e.data.npPage);
      if (m.type === "hello") session.attach(send);
      else session.onPage(m);
    };
    window.addEventListener("message", onMessage);
    frame.current.srcdoc = PAGE;
    return () => {
      window.removeEventListener("message", onMessage);
      session.detach();
    };
  }, [session]);
  return <iframe ref={frame} title="The page" sandbox="allow-scripts" style={{ position: "absolute", inset: 0, width: "100%", height: "100%", border: 0, background: colour }} />;
}
