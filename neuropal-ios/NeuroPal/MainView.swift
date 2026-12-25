import NPCore
import NPDay
import NPHome
import NPPal
import NPReader
import NPSettings
import NPTheme
import SwiftUI
import UIKit

/// The signed-in app: the system's bar, at the bottom of an iPhone and at the
/// top of an iPad, or its sidebar where there is room beside the content. Calm
/// is always the last item; it opens over whatever is there. Pal's sheet opens
/// from anywhere (`nav.open(.pal(tool))`).
struct MainView: View {
    @Environment(AppNavigator.self) private var nav
    @Environment(AppSession.self) private var session
    @Environment(ThemeStore.self) private var themeStore
    @Environment(\.npTheme) private var theme
    /// Room for a sidebar beside the content. (In less it would lie over it.)
    let wide: Bool

    var body: some View {
        @Bindable var nav = nav
        TabView(selection: $nav.tab) {
            Tab(NPTab.home.title, systemImage: NPTab.home.symbol, value: NPTab.home) { HomeRootView().shell(.home) }
            Tab(NPTab.library.title, systemImage: NPTab.library.symbol, value: NPTab.library) { LibraryRootView().shell(.library) }
            Tab(NPTab.pal.title, systemImage: NPTab.pal.symbol, value: NPTab.pal) { PalAssistantView().shell(.pal) }
            Tab(NPTab.settings.title, systemImage: NPTab.settings.symbol, value: NPTab.settings) { SettingsRootView().shell(.settings) }
            Tab(value: NPTab.calm) {
                Color.clear
            } label: {
                Label { Text(NPTab.calm.title) } icon: { Image(uiImage: leaf) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(wide ? .sidebar : .tabBar)
        .tint(theme.selectedInk)
        .task(id: session.phase == .offline) {
            // VoiceOver hears it once each time the server is out of reach.
            guard session.phase == .offline, (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            AccessibilityNotification.Announcement(OfflineNote.words).post()
        }
        .sheet(isPresented: $nav.palOpen) {
            ThemedRoot(store: themeStore) { PalAssistantView(initialTool: nav.palTool) }
                .presentationDetents(UIDevice.current.userInterfaceIdiom == .pad ? [.large] : [.medium, .large])
                .presentationSizing(.form)
                .presentationDragIndicator(.visible)
        }
        .focusedSceneValue(\.npAppShowing, true)
    }

    /// The leaf keeps its own colour; a bar tints every other symbol.
    private var leaf: UIImage {
        UIImage(systemName: NPTab.calm.symbol)?.withTintColor(UIColor(theme.calm), renderingMode: .alwaysOriginal) ?? UIImage()
    }
}

private extension View {
    func shell(_ tab: NPTab) -> some View { modifier(Shell(tab: tab)) }
}

/// What the shell lays over a tab's content, inside the tab, so the bar is
/// never covered: the line that says the server is out of reach, and on an
/// iPhone Pal's bubble while he sits with someone (or always, if they like).
private struct Shell: ViewModifier {
    let tab: NPTab
    @Environment(\.npTheme) private var theme
    @Environment(\.horizontalSizeClass) private var width
    @Environment(AppNavigator.self) private var nav
    @Environment(AppSession.self) private var session
    @Environment(AppPreferences.self) private var prefs
    @Environment(DayStore.self) private var day

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { if session.phase == .offline { OfflineNote() } }
            // A narrow window on an iPad has its buttons where a page's title stands.
            .safeAreaPadding(.top, UIDevice.current.userInterfaceIdiom == .pad && width == .compact ? 20 : 0)
            // The last row scrolls clear of the bubble. nil: the system's margin.
            .contentMargins(.bottom, showsBubble ? 72 : nil, for: .scrollContent)
            .overlay { if showsBubble { PalBubble() } }
            .tint(theme.accentText)
    }

    private var showsBubble: Bool {
        guard UIDevice.current.userInterfaceIdiom == .phone, tab != .pal, !(tab == .library && nav.openDocumentID != nil) else { return false }
        return !prefs.palBubbleHidden || day.day.sit != nil
    }
}

/// The server can't be reached: what is on this device still works. A tap tries again.
private struct OfflineNote: View {
    static let words = "Can’t reach your server. You see what is saved on this device."

    @Environment(AppSession.self) private var session
    @Environment(\.npTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Text(Self.words).font(theme.secondLine).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if session.isChecking {
                ProgressView().frame(minWidth: 48, minHeight: 48)
            } else {
                Button("Try again") { Task { await session.refresh(force: true) } }.buttonStyle(.npText)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity)
        .background(theme.surfaceContainer)
        .overlay(alignment: .top) { NPHairline() }
    }
}
