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
        webView.configuration.userContentController.addUserScript(WKUserScript(source: Self.probe + Self.finger, injectionTime: .atDocumentStart, forMainFrameOnly: false))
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
    func probe(_ what: String) async {
        _ = try? await webView.callAsyncJavaScript("npFinger({ probe: what })", arguments: ["what": what], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .milliseconds(400))
    }

    private static let probe = """
    const NPLOG = { box: null, lines: [], keep: 0 };
    function npLog(s) {
      NPLOG.lines.push(s);
      if (!NPLOG.box) {
        const d = document.createElement("div"); d.setAttribute("data-np-ui", "");
        d.style.cssText = "position:fixed;left:6px;right:6px;top:4px;z-index:99;background:#fff;padding:3px";
        document.documentElement.appendChild(d); NPLOG.box = d;
      }
      NPLOG.box.textContent = "";
      for (const l of NPLOG.lines.slice(-16)) { const e = document.createElement("div"); e.textContent = l; e.style.cssText = "color:#000 !important;font:10px/1.25 monospace !important"; NPLOG.box.appendChild(e); }
    }
    if (window !== window.top) addEventListener("message", (e) => {
      const m = e.data && e.data.__nph; if (!m || (m.type !== "speak" && m.type !== "hush")) return;
      setTimeout(() => {
        const h = CSS.highlights.get("np-word"), r = h ? [...h] : [];
        const b = r[0] ? r[0].getClientRects() : [];
        const tag = r[0] ? r[0].startContainer.parentElement.tagName : "-";
        const s = `${m.type[0]} ${m.word} ${m.playing ? "P" : "p"}${m.follow ? "F" : "f"} n${r.length} ${r[0] ? JSON.stringify(String(r[0]).slice(0, 12)) : ""} ${tag} ${b.length ? [b[0].left, b[0].top, b[0].width, b[0].height].map(Math.round).join(",") : "no box"}`;
        if (/^H/.test(tag) || m.type === "hush" || !b.length) { if (NPLOG.last) npLog(NPLOG.last); NPLOG.last = ""; npLog(s); NPLOG.keep = 2; }
        else if (NPLOG.keep > 0) { NPLOG.keep -= 1; npLog(s); NPLOG.last = ""; }
        else NPLOG.last = s;
      }, 60);
    });
    function PROBE(what) {
      if (what === "noafter") { const c = document.createElement("style"); c.textContent = "html body :is(h1,h2,h3,h4,h5,h6)::after{display:none !important}"; document.head.appendChild(c); }
      if (what === "head" || what === "headword") {
        const t = [...document.querySelectorAll("h2")].map((x) => x.firstChild).find((n) => { const r = document.createRange(); r.selectNode(n); const b = r.getBoundingClientRect(); return b.left >= 0 && b.right <= innerWidth && b.top > 0; });
        const r = document.createRange(); const at = t.data.indexOf(" ") + 1; r.setStart(t, at); r.setEnd(t, t.data.length);
        const name = what === "head" ? "np-flash" : "np-word";
        const h = CSS.highlights.get(name) || new Highlight(); CSS.highlights.set(name, h); h.clear(); h.add(r);
      }
    }
    const NPEV = [], NPT0 = performance.now();
    for (const type of ["pointerdown", "pointerup", "pointercancel", "touchend", "touchcancel", "mousedown", "click"]) addEventListener(type, (e) => {
      NPEV.push(`${window === window.top ? "TOP" : "frame"} ${type} ${e.pointerType || "-"} ${Math.round(e.clientX || 0)},${Math.round(e.clientY || 0)} t${Math.round(performance.now() - NPT0)} s${Math.round(e.timeStamp - NPT0)}`);
      let d = document.getElementById("npev"); if (!d) { d = document.createElement("div"); d.id = "npev"; d.setAttribute("data-np-ui", ""); d.style.cssText = "position:fixed;left:0;right:0;bottom:120px;pointer-events:none;color:#0f0 !important;font:9px monospace !important;z-index:99"; document.documentElement.appendChild(d); }
      d.textContent = "EV " + NPEV.slice(-9).join(" ; ");
    }, { capture: true, passive: true });

    """

    /// In the page and in every chapter: the page passes the finger on to the chapter that is showing.
    private static let finger = """
    if (window === window.top) {
      window.npFinger = (m) => { for (const f of document.querySelectorAll("iframe:not([data-off])")) f.contentWindow.postMessage({ npFinger: m }, "*"); };
    } else addEventListener("message", async (e) => {
      const m = e.data && e.data.npFinger;
      if (!m) return;
      const wait = (ms) => new Promise((done) => setTimeout(done, ms));
      if (m.probe) return PROBE(m.probe);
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
