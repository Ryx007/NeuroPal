import NPAccount
import NPCore
import NPDay
import NPHome
import NPTheme
import SwiftUI

/// What a window shows: a plain surface while the session is checked, sign-in
/// without one, else the app. The calming steps open over any of these.
struct RootView: View {
    @Environment(AppSession.self) private var session
    @Environment(AppNavigator.self) private var nav
    @Environment(ThemeStore.self) private var themeStore
    @Environment(DayStore.self) private var dayStore
    let options: LaunchOptions
    @State private var width: CGFloat = 0

    var body: some View {
        ThemedRoot(store: themeStore) {
            Group {
                if options.widgetGallery {
                    WidgetGalleryView()
                } else {
                    switch session.phase {
                    case .booting: Connecting()
                    case .signedOut:
                        SignInView(creatingAccount: options.signUp, editingServer: options.serverForm, serverText: options.serverText)
                    case .signedIn, .offline: MainView(wide: width >= 1000)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .background(NPBackground())
            .background(CalmHost(open: nav.calmOpen, nav: nav, themeStore: themeStore, dayStore: dayStore).accessibilityHidden(true))
            .focusedSceneValue(\.npNavigator, nav)
        }
    }
}

/// While the server answers the session check: nothing at first, so that a
/// quick start doesn't flicker; after 2 seconds a word, and the calming steps.
private struct Connecting: View {
    @Environment(AppNavigator.self) private var nav
    @Environment(\.npTheme) private var theme
    @State private var slow = false

    var body: some View {
        VStack(spacing: 24) {
            if slow {
                ProgressView()
                Text("Connecting to your server…").font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                Button { nav.open(.calm) } label: { NPButtonLabel("Calming steps", systemImage: "leaf") }.buttonStyle(.npSecondary)
            }
        }
        .padding(24)
        .task {
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            withAnimation(theme.answer) { slow = true }
        }
    }
}
