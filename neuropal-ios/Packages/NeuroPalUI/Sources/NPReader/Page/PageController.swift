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
    func probe() async {
        _ = try? await webView.callAsyncJavaScript("npFinger({ probe: true })", arguments: [:], in: nil, contentWorld: .page)
        try? await Task.sleep(for: .seconds(3))
    }

    private static let probe = """
    async function PROBE(wait) {
      const from = [...document.querySelectorAll("p")].find((x) => x.querySelector("[data-np-atom]") && /\\w+ \\w+ $/.test(x.firstChild.data || ""));
      const colours = ["#e00", "#0a0", "#25f", "#c70", "#a0a", "#088"];
      const css = document.createElement("style");
      css.textContent = colours.map((c, k) => `::highlight(t${k}){background-color:${c};color:#fff}`).join("");
      document.head.appendChild(css);
      const box = document.createElement("div");
      const lines = colours.map((_, k) => {
        const c = from.cloneNode(true);
        c.firstChild.data = `${k} correlation function `;
        const atom = c.querySelector("[data-np-atom]");
        while (atom.nextSibling) atom.nextSibling.remove();
        c.style.margin = "0 0 8px";
        box.appendChild(c);
        return c.firstChild;
      });
      const here = [...document.body.children].find((e) => !e.hasAttribute("data-np-ui") && e.getBoundingClientRect().left >= 0 && e.getBoundingClientRect().height > 0 && e.getBoundingClientRect().top < 300);
      here.before(box);
      const frame = async () => { await new Promise((d) => requestAnimationFrame(() => requestAnimationFrame(d))); await wait(120); };
      const word = (t, i) => { const m = [...t.data.matchAll(/\\S+/g)][i]; const r = document.createRange(); r.setStart(t, m.index); r.setEnd(t, m.index + m[0].length); return r; };
      const h = lines.map((t, k) => { const x = new Highlight(word(t, 1)); x.priority = 4; CSS.highlights.set("t" + k, x); return x; });
      await frame();
      box.style.display = "none"; await frame(); box.style.display = ""; await frame(); // all of it painted, lit
      const hidden = new Highlight(), known = new Highlight();
      CSS.highlights.set("np-none", known);
      const around = (b) => { const r = document.createRange(); r.selectNode(b); return r; };
      const edge = (b) => { const r = document.createRange(); r.setStartBefore(b); r.setEnd(b, 0); return r; };
      const again = [
        () => {},
        (b) => { hidden.add(around(b)); hidden.clear(); },
        (b) => { hidden.add(edge(b)); hidden.clear(); },
        (b) => { known.add(around(b)); known.clear(); },
        (b) => { b.style.backgroundColor = b.style.backgroundColor ? "" : "rgba(0,0,0,0.004)"; },
        (b) => { const r = around(b); hidden.add(r); hidden.delete(r); },
      ];
      for (const step of [2, -1]) {
        lines.forEach((t, k) => { h[k].clear(); if (step > 0) h[k].add(word(t, step)); again[k](t.parentElement); });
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
