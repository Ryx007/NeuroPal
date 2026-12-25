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
    /// The chapter made last.
    private var chapterFrame: WKFrameInfo?

    /// A finger for screenshots: a tap, or a press that is held and drawn along.
    /// It goes to the chapter made last: for documents of one chapter.
    func touch(_ at: [Double], hold: Bool) async {
        guard let chapterFrame else { return }
        let script = """
        const send = (type, x, y) => (document.elementFromPoint(x, y) || document.body).dispatchEvent(new PointerEvent(type,
          { bubbles: true, cancelable: true, composed: true, pointerId: 7, pointerType: "touch", isPrimary: true, clientX: x, clientY: y }));
        const wait = (ms) => new Promise((done) => setTimeout(done, ms));
        send("pointerdown", at[0], at[1]);
        await wait(hold ? 700 : 40);
        if (at.length > 3) { send("pointermove", at[2], at[3]); await wait(150); }
        send("pointerup", at[at.length - 2], at[at.length - 1]);
        """
        _ = try? await webView.callAsyncJavaScript(script, arguments: ["at": at, "hold": hold], in: chapterFrame, contentWorld: .page)
    }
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
        #if DEBUG
        if let frame = action.targetFrame, !frame.isMainFrame { chapterFrame = frame }
        #endif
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
