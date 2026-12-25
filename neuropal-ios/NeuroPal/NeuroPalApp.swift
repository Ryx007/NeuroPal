import NPCore
import NPDay
import NPReader
import NPTheme
import SwiftUI

@main
struct NeuroPalApp: App {
    @State private var model = AppModel(options: LaunchOptions.current)
    @Environment(\.scenePhase) private var phase

    init() {
        // Before launch finishes, so that a tap on a notification that launched the app arrives.
        NotificationRouter.install()
    }

    var body: some Scene {
        WindowGroup { SceneRoot(model: model) }
            .commands { NeuroPalCommands() }
            // Of the whole app: background only once every window is.
            .onChange(of: phase) { _, phase in
                switch phase {
                case .active: model.cameToFront()
                case .background: model.leftFront()
                default: break
                }
            }
            .backgroundTask(.appRefresh(AppModel.refreshTask)) { await model.refreshInBackground() }
            // An upload that finished while the app was away.
            .backgroundTask(.urlSession(LibraryUploads.sessionID)) { await LibraryUploads.finishBackgroundEvents() }
    }
}

/// One window: a navigator of its own, the app's session and stores, and links.
struct SceneRoot: View {
    let model: AppModel
    @State private var navigator = AppNavigator()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        RootView(options: model.options)
            .environment(model.session)
            .environment(navigator)
            .environment(model.themeStore)
            .environment(model.dayStore)
            .environment(model.daySync)
            .environment(model.preferences)
            .onOpenURL { url in if let route = DeepLink.route(for: url) { navigator.open(route) } }
            .task { await model.start(navigator: navigator) }
            .onChange(of: scenePhase) { _, phase in if phase == .active { model.windowBecameActive(navigator) } }
            .onChange(of: model.session.phase) { _, phase in model.sessionPhaseChanged(to: phase) }
    }
}

/// The window in front, for the keyboard commands: its navigator (always), and
/// whether the signed-in app shows there.
extension FocusedValues {
    @Entry var npNavigator: AppNavigator?
    @Entry var npAppShowing: Bool?
}

/// With a keyboard: 1 to 4 for the places, P for Pal, and the calming steps
/// (K), signed in or not. They show in the menu bar and the shortcut list.
struct NeuroPalCommands: Commands {
    @FocusedValue(\.npNavigator) private var nav
    @FocusedValue(\.npAppShowing) private var appShowing

    var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(NPTab.places.enumerated()), id: \.element) { i, tab in
                Button(tab.title) { nav?.open(.tab(tab)) }
                    .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: .command)
                    .disabled(appShowing != true)
            }
            Divider()
            Button("Ask Pal") { nav?.open(.pal(nil)) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(appShowing != true)
            Button("Calming steps") { nav?.open(.calm) }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(nav == nil)
        }
    }
}
