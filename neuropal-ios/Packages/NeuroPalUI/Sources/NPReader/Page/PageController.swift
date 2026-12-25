import NPReading
import UIKit
import WebKit

/// The one web view the reading page lives in, and the way to talk to it.
/// It is made once per open document and handed from view to view, so a
/// window that changes its shape keeps the page.
///
/// The page is ours alone: it goes nowhere, stores nothing, reads no files.
/// Its process can be ended by iOS at any time (a long time in the
/// background): it is loaded again, says `hello`, and is told everything anew.
@MainActor
final class PageController: NSObject {
    let webView: WKWebView
    /// Every event in order; only a chapter's words come a moment later.
    var onEvent: ((PageEvent) -> Void)?
    /// The page has said `hello`.
    private(set) var isLoaded = false

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        // The page selects words by itself. The system's own selection (a
        // second one, with its menu) is only for a mouse: see PageContainer.
        config.preferences.isTextInteractionEnabled = false
        config.dataDetectorTypes = []
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 667), configuration: config)
        super.init()
        webView.configuration.userContentController.add(WeakMessageHandler(self), name: "np")
        webView.navigationDelegate = self
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        let scroll = webView.scrollView
        scroll.backgroundColor = .clear
        scroll.isScrollEnabled = false
        scroll.bounces = false
        scroll.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        webView.isInspectable = true
        webView.configuration.userContentController.addUserScript(WKUserScript(source: Self.finger + Self.probe, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        #endif
        load()
    }

    func load() {
        isLoaded = false
        webView.loadHTMLString(PageAssets.page, baseURL: nil)
    }

    func send(_ command: PageCommand) { send(json: command.json) }

    /// Nothing waits for a page that isn't there: after its `hello` it is told everything.
    func send(json: String) {
        guard isLoaded else { return }
        webView.callAsyncJavaScript("npReceive(m)", arguments: ["m": json], in: nil, in: .page, completionHandler: nil)
    }

    #if DEBUG
    /// A finger for screenshots: a tap, or a press that is held and drawn along, at points of the page.
    func touch(_ at: [Double], hold: Bool) async {
        _ = try? await webView.callAsyncJavaScript("npFinger({ at, hold })", arguments: ["at": at, "hold": hold], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .milliseconds(1000))
    }

    // TEMP-PROBE
    func probe() async {
        _ = try? await webView.callAsyncJavaScript("npFinger({ probe: true })", arguments: [:], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .seconds(6))
    }

    private static let probe = """

    async function PROBE(wait) {
      const out = document.createElement("div");
      out.setAttribute("data-np-ui", "");
      out.style.cssText = "position:fixed;left:8px;right:8px;top:40px;z-index:99;background:#fff;color:#000;font:11px/1.35 monospace;padding:6px;white-space:pre-wrap";
      document.body.appendChild(out);
      const say = (s) => { out.appendChild(document.createTextNode(s + "\\n")); };
      const p = document.querySelector("p");
      const sum = () => { const g = document.createRange(); g.selectNodeContents(p); return Math.round([...g.getClientRects()].reduce((a, r) => a + r.width, 0)); };
      const box = (fam) => { const s = document.createElement("span"); s.style.cssText = `position:absolute;visibility:hidden;white-space:nowrap;font:20px ${fam}`; s.textContent = "nonlinear crystal, which emits"; document.body.appendChild(s); const w = s.getBoundingClientRect().width; s.remove(); return Math.round(w); };
      const f = document.getElementById("np-font");
      const faces = () => [...document.fonts].map((x) => x.family.replace(/\\W/g, "").slice(2, 5) + x.weight + x.style[0] + ":" + x.status).join(" ");
      const state = (n) => say(`${n}: real ${sum()} np ${box('"NP Inter", monospace')} sys ${box("system-ui")} ${faces()}`);
      say(`css ${f.textContent.length} rules ${f.sheet ? f.sheet.cssRules.length : "-"} ${getComputedStyle(p).fontFamily}`);
      state("now");
      const st = document.getElementById("np-style"); st.textContent = st.textContent + " "; await wait(300); state("style again");
      const t = f.textContent; f.textContent = ""; void document.body.offsetWidth; f.textContent = t; await wait(700); state("font again");
      // ways to move a highlight
      const css = document.createElement("style"); css.textContent = [0,1,2,3,4].map((k) => `::highlight(t${k}){background-color:#f00;color:#fff}`).join(""); document.head.appendChild(css);
      const ways = [
        (k, r) => { CSS.highlights.set("t" + k, new Highlight(r)); },
        (k, r) => { CSS.highlights.delete("t" + k); CSS.highlights.set("t" + k, new Highlight(r)); },
        (k, r) => { const h = CSS.highlights.get("t" + k); if (h) { h.clear(); h.add(r); } else CSS.highlights.set("t" + k, new Highlight(r)); },
        (k, r) => { const h = CSS.highlights.get("t" + k); if (h) { for (const o of [...h]) h.delete(o); h.add(r); } else CSS.highlights.set("t" + k, new Highlight(r)); },
        (k, r) => { const h = CSS.highlights.get("t" + k); if (h) for (const o of h) { const e = o.startContainer.parentElement; e.style.backgroundColor = e.style.backgroundColor ? "" : "rgba(0,0,0,0.004)"; } CSS.highlights.delete("t" + k); CSS.highlights.set("t" + k, new Highlight(r)); },
      ];
      const rows = ways.map((_, k) => [0, 1, 2].map((n) => { const b = document.createElement("div"); b.textContent = `way ${k} block ${n} with words`; b.style.cssText = "margin:5px 0 9px"; out.appendChild(b); return b; }));
      const frame = () => new Promise((d) => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(d, 90))));
      for (let n = 0; n < 3; n++) for (let w = 0; w < 2; w++) {
        rows.forEach((r, k) => { const t = r[n].firstChild; const g = document.createRange(); const at = [0, 12][w]; g.setStart(t, at); g.setEnd(t, at + 4); ways[k](k, g); });
        await frame();
      }
    }
    """

    /// In the page and in every chapter: the page passes the finger on to the chapter that is showing.
    private static let finger = """
    if (window === window.top) {
      window.npFinger = (m) => { for (const f of document.querySelectorAll("iframe:not([data-off])")) f.contentWindow.postMessage({ npFinger: m }, "*"); };
    } else addEventListener("message", async (e) => {
      const m = e.data && e.data.npFinger;
      if (!m) return;
      const wait = (ms) => new Promise((done) => setTimeout(done, ms));
      if (m.probe) return PROBE(wait);
      const send = (type, x, y) => (document.elementFromPoint(x, y) || document.body).dispatchEvent(new PointerEvent(type,
        { bubbles: true, cancelable: true, composed: true, pointerId: 7, pointerType: "touch", isPrimary: true, clientX: x, clientY: y }));
      const at = m.at;
      send("pointerdown", at[0], at[1]);
      await wait(m.hold ? 700 : 40);
      if (at.length > 3) { send("pointermove", at[2], at[3]); await wait(150); }
      send("pointerup", at[at.length - 2], at[at.length - 1]);
    });
    """
    #endif

    private func deliver(_ event: PageEvent?) {
        guard let event else { return }
        if event == .hello { isLoaded = true }
        onEvent?(event)
    }
}

extension PageController: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // Only the page itself speaks, never a chapter's frame.
        guard message.frameInfo.isMainFrame, let json = message.body as? String else { return }
        guard PageEvent.isLong(json) else {
            deliver(PageEvent(json: json))
            return
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let event = PageEvent(json: json)
            await self?.deliver(event)
        }
    }
}

extension PageController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let address = action.request.url?.absoluteString
        decisionHandler(action.targetFrame != nil && (address == "about:blank" || address == "about:srcdoc") ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
}

/// The content controller keeps its handlers: this one doesn't keep the page.
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?

    init(_ target: any WKScriptMessageHandler) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// A page loaded before it is needed: a saved document then opens at once.
@MainActor
enum PageReserve {
    private static var spare: PageController?

    static func prepare() { if spare == nil { spare = PageController() } }

    static func take() -> PageController {
        defer { spare = nil }
        return spare ?? PageController()
    }
}
