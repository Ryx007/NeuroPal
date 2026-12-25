import NPCore
import NPDay
import NPHome
import NPTheme
import SwiftUI
import UIKit

/// Shows the calming steps while `open`, over everything in the scene this view
/// sits in.
struct CalmHost: UIViewRepresentable {
    let open: Bool
    let nav: AppNavigator
    let themeStore: ThemeStore
    let dayStore: DayStore

    func makeCoordinator() -> CalmWindow { CalmWindow(nav: nav, themeStore: themeStore, dayStore: dayStore) }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        // They can be asked for before the first screen is there (a widget's link).
        view.moved = { [weak view, window = context.coordinator] in window.set(open: nil, in: view?.window?.windowScene) }
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) { context.coordinator.set(open: open, in: view.window?.windowScene) }

    static func dismantleUIView(_ view: Anchor, coordinator: CalmWindow) { coordinator.set(open: false, in: nil) }

    final class Anchor: UIView {
        var moved: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            moved?()
        }
    }
}

/// The calming steps in a window of their own, above sheets, alerts and an open
/// book. Nothing underneath is closed: it is all still there afterwards.
@MainActor
final class CalmWindow {
    private let nav: AppNavigator
    private let themeStore: ThemeStore
    private let dayStore: DayStore
    private var wanted = false
    private var window: UIWindow?
    private weak var before: UIWindow?

    init(nav: AppNavigator, themeStore: ThemeStore, dayStore: DayStore) {
        self.nav = nav
        self.themeStore = themeStore
        self.dayStore = dayStore
    }

    /// `open` nil: as last asked, now that there is a scene.
    func set(open: Bool?, in scene: UIWindowScene?) {
        if let open { wanted = open }
        if wanted, window == nil, let scene { show(in: scene) } else if !wanted, window != nil { hide() }
    }

    private func show(in scene: UIWindowScene) {
        before = scene.keyWindow
        before?.endEditing(true)
        let steps = UIHostingController(rootView: ThemedRoot(store: themeStore) { CalmStepsView() }.environment(nav).environment(dayStore))
        steps.view.accessibilityViewIsModal = true
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = themeStore.theme(reduceMotion: true).isLight ? .light : .dark
        window.rootViewController = steps
        window.makeKeyAndVisible()
        self.window = window
        fade(window, from: 0, to: 1)
        // Someone who breathes along doesn't touch the screen.
        UIApplication.shared.isIdleTimerDisabled = true
        UIAccessibility.post(notification: .screenChanged, argument: steps.view)
    }

    private func hide() {
        guard let window else { return }
        self.window = nil
        UIApplication.shared.isIdleTimerDisabled = false
        // (No window was key yet when the steps came with the start of the app.)
        (before ?? window.windowScene?.windows.first { $0 !== window && !$0.isHidden })?.makeKey()
        fade(window, from: 1, to: 0) { window.isHidden = true }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    private func fade(_ window: UIWindow, from: CGFloat, to: CGFloat, then: @escaping () -> Void = {}) {
        guard themeStore.theme(reduceMotion: UIAccessibility.isReduceMotionEnabled).animates else { return then() }
        window.alpha = from
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { window.alpha = to } completion: { _ in then() }
    }
}
