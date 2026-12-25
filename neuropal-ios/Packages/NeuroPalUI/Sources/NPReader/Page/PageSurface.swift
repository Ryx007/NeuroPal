import NPReading
import SwiftUI
import UIKit
import WebKit

/// The page in the SwiftUI view, with the hardware keyboard's keys.
struct PageSurface: UIViewRepresentable {
    let page: PageController
    var singleKeys: Bool
    /// No panel is open, which may have had a text field.
    var takesKeys: Bool
    var onKey: @MainActor (ReaderKey) -> Void
    /// A mouse or trackpad is over the page.
    var onPointer: @MainActor () -> Void

    func makeUIView(context: Context) -> PageContainer { PageContainer() }

    func updateUIView(_ view: PageContainer, context: Context) {
        view.host(page)
        view.singleKeys = singleKeys
        view.onKey = onKey
        view.onPointer = onPointer
        view.takesKeys = takesKeys
    }
}

/// What a key asks for (docs/READER-UX.md §4).
enum ReaderKey: Equatable {
    case turn(Int), sentence(Int), paragraph(Int), first, last, play, bars, bookmark, search, contents, display, study, ruler, up, down, calm, escape

    /// The names the page uses for the same keys.
    init?(_ key: String, shift: Bool) {
        switch key {
        case "ArrowLeft": self = shift ? .sentence(-1) : .turn(-1)
        case "ArrowRight": self = shift ? .sentence(1) : .turn(1)
        case "ArrowUp": self = shift ? .paragraph(-1) : .up
        case "ArrowDown": self = shift ? .paragraph(1) : .down
        case "PageUp": self = .turn(-1)
        case "PageDown": self = .turn(1)
        case "Home": self = .first
        case "End": self = .last
        case " ": self = shift ? .turn(-1) : .play
        case "Enter": self = .bars
        case "Escape": self = .escape
        case "b", "B": self = .bookmark
        case "/": self = .search
        case "t", "T": self = .contents
        case "d", "D": self = .display
        case "s", "S": self = .study
        case "f", "F": self = .bars
        case "r", "R": self = .ruler
        case "c", "C": self = .calm
        default: return nil
        }
    }

    /// Letters and signs, which can be switched off.
    static func isSingle(_ key: String) -> Bool { key.count == 1 && key != " " }
}

final class PageContainer: UIView, UIGestureRecognizerDelegate {
    var singleKeys = true
    var onKey: (@MainActor (ReaderKey) -> Void)?
    var onPointer: (@MainActor () -> Void)?
    var takesKeys = true {
        didSet {
            // (a sheet needs a moment to be gone)
            if takesKeys, !oldValue { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.takeKeys() } }
        }
    }
    private weak var page: PageController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Sees every touch begin, takes none.
        let watcher = UITapGestureRecognizer()
        watcher.delegate = self
        watcher.cancelsTouchesInView = false
        addGestureRecognizer(watcher)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
        // (not a pencil's tip above the glass)
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        addGestureRecognizer(hover)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func host(_ page: PageController) {
        guard self.page !== page || page.webView.superview !== self else { return }
        self.page = page
        addSubview(page.webView)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let web = page?.webView, web.superview === self, web.frame != bounds { web.frame = bounds }
    }

    // MARK: Mouse and finger

    @objc private func hovered(_ hover: UIHoverGestureRecognizer) { if hover.state == .began { onPointer?() } }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A finger selects the page's way, a mouse the system's.
        let mouse = touch.type == .indirectPointer
        if let p = page?.webView.configuration.preferences, p.isTextInteractionEnabled != mouse { p.isTextInteractionEnabled = mouse }
        return false
    }

    // MARK: Keys

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { DispatchQueue.main.async { [weak self] in self?.takeKeys() } }
    }

    private func takeKeys() { if window != nil, takesKeys { becomeFirstResponder() } }

    private static let keys: [(input: String, name: String, title: String?)] = [
        (UIKeyCommand.inputLeftArrow, "ArrowLeft", nil), (UIKeyCommand.inputRightArrow, "ArrowRight", nil),
        (UIKeyCommand.inputUpArrow, "ArrowUp", nil), (UIKeyCommand.inputDownArrow, "ArrowDown", nil),
        (UIKeyCommand.inputPageUp, "PageUp", nil), (UIKeyCommand.inputPageDown, "PageDown", nil),
        (UIKeyCommand.inputHome, "Home", "First page"), (UIKeyCommand.inputEnd, "End", "Last page"),
        (" ", " ", "Play or pause"), ("\r", "Enter", nil), (UIKeyCommand.inputEscape, "Escape", nil),
        ("b", "b", "Bookmark this page"), ("/", "/", "Search in this document"), ("t", "t", "Contents"), ("d", "d", "Display options"),
        ("s", "s", "Study"), ("f", "f", "Show or hide the bars"), ("r", "r", "Reading ruler"), ("c", "c", "Calming steps"),
    ]

    private lazy var allCommands: [(command: UIKeyCommand, name: String)] = Self.keys.flatMap { key -> [(UIKeyCommand, String)] in
        let shifted = key.name.hasPrefix("Arrow") || key.name == " "
        return (shifted ? [UIKeyModifierFlags(), .shift] : [[]]).map { flags in
            let c = UIKeyCommand(title: flags.isEmpty ? key.title ?? "" : "", action: #selector(pressed), input: key.input, modifierFlags: flags)
            if flags.isEmpty { c.discoverabilityTitle = key.title }
            // Before the web view scrolls with it.
            c.wantsPriorityOverSystemBehavior = true
            return (c, key.name)
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        allCommands.filter { singleKeys || !ReaderKey.isSingle($0.name) }.map(\.command)
    }

    @objc private func pressed(_ command: UIKeyCommand) {
        guard let name = allCommands.first(where: { $0.command.input == command.input && $0.command.modifierFlags == command.modifierFlags })?.name,
              let key = ReaderKey(name, shift: command.modifierFlags.contains(.shift)) else { return }
        onKey?(key)
    }
}
