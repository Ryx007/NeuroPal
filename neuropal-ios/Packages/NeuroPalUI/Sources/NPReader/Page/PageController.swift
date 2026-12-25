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
      out.style.cssText = "position:fixed;left:8px;right:8px;bottom:8px;z-index:99;background:#fff;color:#000 !important;font:11px/1.3 monospace;padding:4px;white-space:pre-wrap";
      document.body.appendChild(out);
      const say = (s) => { const d = document.createElement("div"); d.textContent = s; d.style.cssText = "color:#000 !important;font-size:11px !important;line-height:1.3 !important"; out.appendChild(d); };
      const p = document.querySelector("p");
      const sum = () => { const g = document.createRange(); g.selectNodeContents(p); return Math.round([...g.getClientRects()].reduce((a, r) => a + r.width, 0)); };
      const faces = () => [...document.fonts].filter((x) => /Inter/.test(x.family)).map((x) => x.weight + x.style[0] + ":" + x.status[0]).join(" ");
      const state = (n) => say(`${n}: ${sum()} ${faces()}`);
      state("now");
      const got = await document.fonts.load('400 20px "NP Inter"', "abc").catch((e) => String(e)); await wait(500);
      state("load() " + (got.length ?? got));
      for (const f of document.fonts) if (/Inter/.test(f.family)) f.load().catch(() => {});
      await wait(600); state("each.load()");
      // ways to move a highlight, in the text itself
      const colours = ["#e00", "#0a0", "#25f", "#c70", "#a0a"];
      const css = document.createElement("style"); css.textContent = colours.map((c, k) => `::highlight(t${k}){background-color:${c};color:#fff;text-decoration:underline #fff 2px;text-underline-offset:.18em}`).join(""); document.head.appendChild(css);
      const put = (k, r) => { const h = new Highlight(r); h.priority = 4; CSS.highlights.set("t" + k, h); };
      const ways = [
        put,
        (k, r) => { CSS.highlights.delete("t" + k); put(k, r); },
        (k, r) => { const h = CSS.highlights.get("t" + k); if (h) { h.clear(); h.add(r); } else put(k, r); },
        (k, r) => { const h = CSS.highlights.get("t" + k); CSS.highlights.delete("t" + k); put(k, r); if (h) for (const o of h) { const e = o.startContainer.parentElement; e.style.backgroundColor = e.style.backgroundColor ? "" : "rgba(0,0,0,0.004)"; } },
        (k, r) => { CSS.highlights.delete("t" + k); requestAnimationFrame(() => put(k, r)); },
      ];
      const blocks = [...document.querySelectorAll("h1,h2,h3,p,.np-title")].filter((e) => { const b = e.getBoundingClientRect(); return b.left >= 0 && b.right <= innerWidth && b.top > 0 && b.bottom < innerHeight && e.textContent.trim().length > 3; });
      const texts = (e) => { const w = document.createTreeWalker(e, NodeFilter.SHOW_TEXT), l = []; for (let n = w.nextNode(); n; n = w.nextNode()) if (/\\S/.test(n.data)) l.push(n); return l; };
      const word = (e, last) => { const l = texts(e), n = last ? l[l.length - 1] : l[0]; const m = [...n.data.matchAll(/\\S+/g)]; const w = last ? m[m.length - 1] : m[0]; const g = document.createRange(); g.setStart(n, w.index); g.setEnd(n, w.index + w[0].length); return g; };
      const frame = () => new Promise((d) => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(d, 120))));
      say(`${blocks.length} blocks; red set, green delete+set, blue clear+add, orange delete+set+touch, violet delete, set later`);
      for (let k = 0; k < ways.length && k + 1 < blocks.length; k++) {
        ways[k](k, word(blocks[k], true)); await frame();
        ways[k](k, word(blocks[k + 1], false)); await frame();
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
