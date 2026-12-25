import NPCore
import NPDay
import NPDayViews
import NPTheme
import NPTokens
import SwiftUI

/// Home (docs/DESIGN.md): the greeting and the date, then the person's own
/// tiles in their own order and sizes, as sections of one page. From 700
/// points two columns: the large ones left, medium and small ones right.
///
/// One accent button at most, in the raised panel (the next anchor, or Pal's
/// suggestion when there is none). While someone is overwhelmed the calming
/// steps are offered at once and everything else is quiet.
public struct HomeRootView: View {
    @Environment(DayStore.self) private var day
    @Environment(AppNavigator.self) private var nav
    @Environment(AppSession.self) private var session
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height

    @State private var reading: PalLogic.ReadingItem?
    @State private var width: CGFloat = 0
    @State private var sheet: HomeSheet?
    @State private var undo = NPUndo()

    public init() {}

    public var body: some View {
        TimelineView(.everyMinute) { context in page(now: context.date) }
            .background(NPBackground())
            .overlay(alignment: .bottom) { NPUndoBar(undo) }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .task(id: session.phase) { await loadReading() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await loadReading() } } }
            .onAppear {
                day.pal = theme.appearance.pal
                openLaunchSheet()
            }
            .onChange(of: theme.appearance.pal) { _, pal in day.pal = pal }
            .sheet(item: $sheet) { which in
                Group {
                    switch which {
                    case .anchors: AnchorsView()
                    case .anchor(let a):
                        AnchorFormView(anchor: a) { gone in
                            undo.deleted("Deleted “\(PalLogic.shorten(gone.title, 28))”.") { day.restoreAnchor(gone) }
                        }
                    case .minimumDay: MinimumDaySheet()
                    }
                }
                .npTheme(theme)
                .contentMargins(.bottom, nil, for: .scrollContent) // not the tab's room for Pal's bubble
            }
    }

    // MARK: The page

    private var wide: Bool { width >= 700 }
    private var lying: Bool { height == .compact }
    private var field: Bool { NPFieldBand.shows(in: theme) && !lying }

    private func page(now: Date) -> some View {
        let red = day.day.currentCheckIn(now: now)?.state == .red
        let tiles = visibleTiles(now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    if field {
                        NPFieldBand(resting: red).opacity(red ? 0.35 : 1)
                            .frame(height: wide ? 120 : 88)
                            .padding(.horizontal, wide ? -32 : -20)
                    }
                    // A phone lying down is low: one line, and no big title.
                    let line = lying ? AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    line {
                        Text(greeting(now)).font(lying ? theme.sectionTitle : theme.pageTitle(wide: width >= 1024)).tracking(theme.displayTracking)
                            .foregroundStyle(theme.onSurface)
                            .accessibilityAddTraits(.isHeader)
                        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if wide {
                    columns(tiles, now: now)
                } else {
                    ForEach(tiles) { section($0, now: now) }
                }
            }
            .padding(.horizontal, wide ? 32 : 20)
            .padding(.top, field ? 0 : lying ? 12 : 24)
            .padding(.bottom, 32)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .environment(\.npQuiet, red)
    }

    private func greeting(_ now: Date) -> String {
        let hello: String
        switch PalLogic.partOfDay(now) {
        case .morning: hello = "Good morning"
        case .afternoon: hello = "Good afternoon"
        case .evening: hello = "Good evening"
        case .night: hello = "Hello"
        }
        return session.user?.name?.split(separator: " ").first.map { "\(hello), \($0)" } ?? hello
    }

    private func visibleTiles(_ now: Date) -> [Appearance.HomeTile] {
        // Until the person arranges Home, Classic keeps its original order.
        let home = Tokens.homeForSkin(theme.appearance.home, theme.appearance.skin)
        let suggests = day.nextAnchor(after: now) == nil
        return Tokens.effectiveTiles(home, date: now).filter {
            switch $0.id {
            case "reading": return reading != nil
            // Pal speaks once: in the panel while there is no anchor to show there.
            case "pal": return !(suggests && home.tiles.contains { $0.id == "anchor" && !$0.hidden })
            default: return true
            }
        }
    }

    private func columns(_ tiles: [Appearance.HomeTile], now: Date) -> some View {
        let left = tiles.filter { $0.size == "L" }
        let right = tiles.filter { $0.size != "L" }
        return HStack(alignment: .top, spacing: 48) {
            ForEach([left, right].filter { !$0.isEmpty }, id: \.first?.id) { column in
                VStack(alignment: .leading, spacing: 32) { ForEach(column) { section($0, now: now) } }
                    .frame(maxWidth: 560, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func section(_ t: Appearance.HomeTile, now: Date) -> some View {
        switch t.id {
        case "state": CheckInSection(size: t.size, now: now)
        case "anchor": NextSection(size: t.size, now: now, reading: reading, open: { sheet = $0 })
        case "focus": SitSection(size: t.size, now: now)
        case "mvd": MinimumDaySection(size: t.size, now: now, undo: undo, openAll: { sheet = .minimumDay })
        case "reading": if let reading { ReadingSection(size: t.size, item: reading) }
        case "pal": PalSection(size: t.size, now: now)
        default: EmptyView()
        }
    }

    // MARK: -

    private func loadReading() async {
        reading = await ReadingLookup.current(api: session.isSignedIn ? session.api : nil, useSnapshot: day.isPersistent,
                                              wordsPerMinute: prefs.wordsPerMinute, fallbackToFirst: true)
    }

    /// Mock screenshots only: -NPHomeSheet anchors | newAnchor | editAnchor | minimumDay.
    private func openLaunchSheet() {
        guard !day.isPersistent else { return }
        switch DebugLaunch.string("NPHomeSheet") {
        case "anchors": sheet = .anchors
        case "newAnchor": sheet = .anchor(nil)
        case "editAnchor": sheet = .anchor(day.day.anchors.first)
        case "minimumDay": sheet = .minimumDay
        default: break
        }
    }
}

/// What Home opens over itself.
enum HomeSheet: Identifiable {
    case anchors
    /// One anchor to change, or a new one.
    case anchor(DayAnchor?)
    case minimumDay

    var id: String {
        switch self {
        case .anchors: return "anchors"
        case .anchor(let a): return "anchor \(a?.id ?? "")"
        case .minimumDay: return "minimumDay"
        }
    }
}

#Preview("Home, Classic") { HomePreview(theme: .classic) { HomeRootView() } }

#Preview("Home, Signal") { HomePreview(theme: .signal) { HomeRootView() } }

/// The environment Home's previews need, all in memory.
struct HomePreview<Content: View>: View {
    let theme: NPTheme
    @ViewBuilder var content: Content
    @State private var session = AppSession(
        store: MemorySessionStore(StoredSession(host: "https://mock.neuropal.invalid", token: "mock-token", user: MockFixtures.user)),
        makeAPI: { host in MockNeuroPalAPI(host: host, latency: .zero) })
    @State private var nav = AppNavigator()
    @State private var day = DayStore(persist: false)
    @State private var prefs = AppPreferences(defaults: nil)

    var body: some View {
        content.environment(session).environment(nav).environment(day).environment(prefs).npTheme(theme)
    }
}
