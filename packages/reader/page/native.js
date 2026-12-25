// The phone apps' side of the page: commands come in through
// window.npReceive(json), events go out through whichever bridge is there.
//   React Native  window.ReactNativeWebView.postMessage
//   iOS           a WKScriptMessageHandler named "np"
//   Flutter       a JavaScriptChannel named "NP"
const { PageView } = HOST;

function send(event) {
  const s = JSON.stringify(event);
  if (window.ReactNativeWebView) window.ReactNativeWebView.postMessage(s);
  else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.np) window.webkit.messageHandlers.np.postMessage(s);
  else if (window.NP && window.NP.postMessage) window.NP.postMessage(s);
  else if (window.npListener) window.npListener(s);
}

const view = new PageView(document.getElementById("page"), send);

// KaTeX as the app sent it ({ type: "mathKit", script, css }): this page is
// ours alone, so the script can go straight in.
function mathKit(m) {
  if (m.script && !window.katex) {
    const el = document.createElement("script");
    el.textContent = m.script;
    document.head.appendChild(el);
  }
  if (!window.katex) return;
  view.receive({ type: "mathKit", css: m.css, renderMath: renderTex(window.katex) });
}
const renderTex = (katex) => (tex, display) => {
  try {
    return katex.renderToString(tex, { displayMode: display, throwOnError: false, strict: "ignore", trust: false, maxSize: 20, maxExpand: 300, output: "htmlAndMathml" });
  } catch (e) {
    return null;
  }
};

window.npReceive = (data) => {
  let list;
  try {
    list = typeof data === "string" ? JSON.parse(data) : data;
  } catch (e) {
    return;
  }
  for (const m of Array.isArray(list) ? list : [list]) {
    if (m && m.type === "mathKit") mathKit(m);
    else view.receive(m);
  }
};
window.addEventListener("error", (e) => send({ type: "fault", message: String(e.message || "error"), line: e.lineno || 0 }));
send({ type: "hello", version: 1 });
