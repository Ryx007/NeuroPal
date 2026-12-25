import NPAccount
import NPCore
import NPDay
import NPTheme
import NPTokens
import SwiftUI

/// Everything Settings can open. The topics stand in its list; the rest
/// belong to one of them.
enum SettingsPlace: String, Hashable, Identifiable {
    case look, reading, pal, day, account, advanced, about
    case lookDetails, voices, palLook

    static let topics: [[SettingsPlace]] = [[.look, .reading, .pal, .day], [.account, .advanced, .about]]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .look: return "Look"
        case .reading: return "Reading aloud"
        case .pal: return "Pal"
        case .day: return "Your day"
        case .account: return "Account"
        case .advanced: return "Advanced"
        case .about: return "About"
        case .lookDetails: return "Details"
        case .voices: return "Voice"
        case .palLook: return "Pal’s look"
        }
    }

    /// Mock screenshots only: `-NPSettingsPane look` opens on that page.
    static var launch: SettingsPlace? {
        guard DebugLaunch.mock else { return nil }
        return DebugLaunch.string("NPSettingsPane").flatMap(SettingsPlace.init(rawValue:))
    }
}

/// Settings: a list of topics, each with what is set now. A topic opens its
/// page; on a wide screen the page stands beside the list.
public struct SettingsRootView: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var path: [SettingsPlace] = SettingsPlace.launch.map { [$0] } ?? []

    public init() {}

    public var body: some View {
        if sizeClass == .regular {
            SettingsBeside(path: $path)
        } else {
            NavigationStack(path: $path) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 32) {
                        Text("Settings").font(theme.pageTitle()).tracking(theme.displayTracking).foregroundStyle(theme.onSurface)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(SettingsPlace.topics, id: \.self) { group in
                            VStack(spacing: 0) {
                                ForEach(group) { place in
                                    NavigationLink(value: place) { TopicRow(place: place, arrow: true) }.buttonStyle(.npRow)
                                    NPHairline()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                }
                .background(NPBackground())
                .toolbar(.hidden, for: .navigationBar)
                .navigationTitle("Settings")
                .navigationDestination(for: SettingsPlace.self) { SettingsPage(place: $0) }
            }
        }
    }
}

/// The list at the left, the open topic at the right.
private struct SettingsBeside: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.tabBarPlacement) private var bar
    @Binding var path: [SettingsPlace]

    private var topic: SettingsPlace { path.first ?? .look }

    var body: some View {
        switch DebugLaunch.string("NPTry") {
        case "b": columns.id(bar == .sidebar)
        case "c": stacks
        default: columns
        }
    }

    private var columns: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            list
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { NPBarTitle("Settings") }
                .toolbar(removing: .sidebarToggle)
                .navigationSplitViewColumnWidth(min: 300, ideal: 330, max: 380)
        } detail: {
            page
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var stacks: some View {
        HStack(spacing: 0) {
            NavigationStack { list.toolbar(.hidden, for: .navigationBar) }.frame(width: 330)
            page
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(SettingsPlace.topics, id: \.self) { group in
                    VStack(spacing: 4) {
                        ForEach(group) { place in
                            let on = place == topic
                            Button { path = [place] } label: {
                                TopicRow(place: place, arrow: false).padding(.horizontal, 12)
                                    .background(theme.controlShape.fill(on ? theme.selected : Color.clear))
                            }
                            .buttonStyle(.npRow)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(NPBackground())
        .navigationTitle("Settings")
    }

    private var page: some View {
        NavigationStack(path: Binding(get: { Array(path.dropFirst()) }, set: { path = [topic] + $0 })) {
            SettingsPage(place: topic).navigationDestination(for: SettingsPlace.self) { SettingsPage(place: $0) }
        }
        .id(topic)
    }
}

/// A topic and what is set now. With very large text the value goes below.
private struct TopicRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(ThemeStore.self) private var look
    @Environment(AppPreferences.self) private var prefs
    @Environment(AppSession.self) private var session
    @Environment(DaySync.self) private var sync
    let place: SettingsPlace
    let arrow: Bool

    var body: some View {
        let big = typeSize.isAccessibilitySize
        let row = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 8) {
            row {
                Text(place.title).font(theme.rowTitle).foregroundStyle(theme.onSurface)
                if !big { Spacer(minLength: 0) }
                if let value {
                    Text(value).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
                        .multilineTextAlignment(big ? .leading : .trailing)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if arrow {
                if big { Spacer(minLength: 0) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.outline)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var value: String? {
        switch place {
        case .look:
            let a = look.appearance
            return a.skin == .signal ? "Signal, \(a.signal.base)" : "Classic, \(a.classic.theme.capitalizedFirst)"
        case .reading: return "\(Int(prefs.wordsPerMinute)) words a minute"
        case .pal: return "\(look.appearance.pal.name), \(look.appearance.pal.talk.lowercased())"
        case .day:
            switch sync.phase {
            case .off: return "On this device only"
            case .syncing, .synced: return "In sync"
            default: return "Not synced"
            }
        case .account: return session.isLocalMode ? "Single user" : session.user?.name.flatMap { $0.isEmpty ? nil : $0 } ?? session.user?.email
        case .about: return AboutSettingsView.version
        default: return nil
        }
    }
}

/// One page of Settings.
private struct SettingsPage: View {
    let place: SettingsPlace

    var body: some View {
        switch place {
        case .look: LookSettingsView()
        case .lookDetails: LookDetailsView()
        case .reading: ReadingSettingsView()
        case .voices: VoiceListView()
        case .pal: PalSettingsView()
        case .palLook: PalLookView()
        case .day: DaySettingsView()
        case .account: SettingsScroll("Account") { AccountSettingsView() }
        case .advanced: SettingsScroll("Advanced") { ServerSettingsView() }
        case .about: AboutSettingsView()
        }
    }
}

#Preview("Settings, Classic") { SettingsPreviewHost(appearance: .default) { SettingsRootView() } }

#Preview("Settings, Signal") { SettingsPreviewHost(appearance: Appearance(skin: .signal)) { SettingsRootView() } }

/// Previews with the real stores (in memory) and the mock server.
struct SettingsPreviewHost<Content: View>: View {
    @State private var store: ThemeStore
    @State private var prefs = AppPreferences(defaults: nil)
    @State private var session: AppSession
    @State private var nav = AppNavigator()
    @State private var day: DayStore
    @State private var sync: DaySync
    private let content: Content

    init(appearance: Appearance, @ViewBuilder content: () -> Content) {
        let session = AppSession(
            host: URL(string: "https://mock.neuropal.invalid")!,
            store: MemorySessionStore(StoredSession(host: "https://mock.neuropal.invalid", token: "mock-token")),
            makeAPI: { host in MockNeuroPalAPI(host: host, latency: .zero) })
        let day = DayStore(persist: false)
        _store = State(initialValue: ThemeStore(appearance: appearance, persist: false))
        _session = State(initialValue: session)
        _day = State(initialValue: day)
        _sync = State(initialValue: DaySync(store: day, session: session, defaults: nil))
        self.content = content()
    }

    var body: some View {
        ThemedRoot(store: store) { content }
            .environment(store).environment(prefs).environment(session).environment(nav).environment(day).environment(sync)
            .task { await session.boot() }
    }
}
