import NPCore
import NPReading
import NPTheme
import SwiftUI
import UIKit

/// One document, open. Reading shows only the page; one tap brings the
/// controls (docs/READER-UX.md §1). The text and the voice live in
/// `ReaderSession`, so nothing is lost when the window changes its shape.
struct ReaderView: View {
    /// Made where the document is opened (LibraryRootView), never in here: a
    /// view is made again and again, a session once.
    let session: ReaderSession
    /// Back to where the document was opened from.
    let close: () -> Void
    @Environment(AppNavigator.self) private var nav
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.npTheme) private var theme
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    /// A mouse or trackpad was over the page.
    @State private var hasPointer = false
    @State private var minute = ReaderLook.minuteNow
    @State private var topBar: CGFloat = 0
    @State private var bottomPanel: CGFloat = 0
    @State private var foot: CGFloat = 48

    private var look: ReaderLook {
        ReaderLook(theme: theme, settings: session.store.settings, isEpub: session.isEpub, minute: minute, reduceMotion: reduceMotion || !theme.animates)
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 840
            let stays = voiceOver || (hasPointer && geo.size.width >= 1024)
            let look = self.look
            let covered = sheetPanel(wide).wrappedValue != nil
            HStack(spacing: 0) {
                stage(look, geo.safeAreaInsets, stays, covered)
                if wide, let panel = session.panel, !panel.isAlwaysSheet {
                    Rectangle().fill(theme.hairline).frame(width: 1).ignoresSafeArea()
                    ReaderPanelView(session: session, panel: panel, covers: false)
                        .frame(width: min(400, geo.size.width * 0.42))
                        .background(theme.surfaceContainer.ignoresSafeArea())
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(motion, value: session.panel)
            .sheet(item: sheetPanel(wide)) { panel in
                ReaderPanelView(session: session, panel: panel, covers: true)
                    .npTheme(theme)
                    .readerSheet(panel, theme)
            }
            .onChange(of: stays, initial: true) { _, now in session.barsStay = now }
        }
        .background(look.background.ignoresSafeArea())
        .statusBarHidden(!showsBars && !voiceOver)
        .persistentSystemOverlays(showsBars ? .automatic : .hidden)
        .task { session.open() }
        .task(id: session.store.settings.warmth) {
            // The evening comes by itself.
            while !Task.isCancelled {
                minute = ReaderLook.minuteNow
                try? await Task.sleep(for: .seconds(240))
            }
        }
        .onAppear {
            session.keyCloses = close
            session.keyOpensCalm = { nav.open(.calm) }
            launch()
        }
        .onChange(of: scene) { _, now in
            if now == .active { session.becameActive() } else if now == .background { session.resignedActive() }
        }
        .onChange(of: session.app.phase) { _, now in if now == .signedIn { session.connectionIsBack() } }
        .onChange(of: [prefs.wordsPerMinute, prefs.pitch]) { session.voiceSettingsChanged() }
        .onChange(of: prefs.voiceIdentifier) { session.voiceSettingsChanged() }
        .onChange(of: session.store.voices) { session.voiceSettingsChanged() }
        .onChange(of: session.store.equations) { session.equationsChanged() }
        .onChange(of: nav.askOpen, initial: true) { _, open in
            // "Ask about it" in the library, a link from elsewhere.
            if open {
                session.panel = .ask
                nav.askOpen = false
            }
        }
        .confirmationDialog("Open this link outside the book?", isPresented: Binding(get: { session.outsideLink != nil }, set: { if !$0 { session.outsideLink = nil } }),
                            titleVisibility: .visible, presenting: session.outsideLink) { url in
            Button("Open \(url.host() ?? "the address")") { openURL(url) }
            Button("Stay here", role: .cancel) {}
        } message: { url in
            Text(url.absoluteString.prefix(200))
        }
        .accessibilityAction(.magicTap) { session.toggleVoice() }
        .accessibilityAction(.escape) { if session.panel != nil { session.panel = nil } else { close() } }
    }

    private var motion: Animation? { reduceMotion || !theme.animates ? nil : .easeOut(duration: 0.2) }
    private var showsBars: Bool { session.barsStay ? !session.barsHidden : session.skimming }

    private func sheetPanel(_ wide: Bool) -> Binding<ReaderSession.Panel?> {
        Binding(get: { session.panel.flatMap { !wide || $0.isAlwaysSheet ? $0 : nil } }, set: { if $0 == nil { session.panel = nil } })
    }

    // MARK: The page and what lies on it

    @ViewBuilder
    private func stage(_ look: ReaderLook, _ safe: EdgeInsets, _ stays: Bool, _ covered: Bool) -> some View {
        let bars = showsBars
        ZStack {
            (bars && !stays ? look.desk : look.background).ignoresSafeArea()
            switch session.phase {
            case .stopped(let why): StopView(session: session, why: why, look: look, close: close)
            case .preparing(let percent): PreparingView(percent: percent, look: look, close: close)
            case .opening, .reading: page(look, safe, bars: bars, stays: stays, covered: covered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func page(_ look: ReaderLook, _ safe: EdgeInsets, bars: Bool, stays: Bool, covered: Bool) -> some View {
        // The same with and without the status bar, or the text would jump.
        let top = max(safe.top, 24)
        return ZStack {
            PageSurface(page: session.page, singleKeys: session.store.singleKeys, takesKeys: session.panel == nil, onKey: { session.press($0) }, onPointer: { hasPointer = true })
                .ignoresSafeArea()
                .opacity(session.showsOriginal ? 0 : 1)
                .accessibilityHidden(session.showsOriginal || session.atTheEnd)
            if session.phase == .opening { OpeningView(look: look, close: close) }
            if session.showsOriginal {
                OriginalPagesView(session: session, pages: session.originals, bottom: foot)
            }
            if session.atTheEnd { EndView(session: session, look: look, close: close) }

            // Under the page: the status, a chip, Listen; while listening, its bar.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                FootView(session: session, look: look, chipsOnly: stays && bars)
                    .background { if session.scrolls { FootFade(color: look.background) } }
                    // (the row may reach into the home indicator's room, which is empty while reading)
                    .padding(.bottom, bars ? 0 : -min(14, safe.bottom))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 }
                    .opacity(bars && !stays ? 0 : 1)
                    .accessibilityHidden(bars && !stays)
                if stays, bars { SkimPanel(session: session, slim: true).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomPanel = $0 } }
            }

            // The controls.
            VStack(spacing: 0) {
                if bars {
                    TopBar(session: session, slim: stays, close: close)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topBar = $0 }
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer(minLength: 0)
                if bars, !stays {
                    SkimPanel(session: session, slim: false)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomPanel = $0 }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(motion, value: bars)

            SelectionLayer(session: session, look: look, safe: safe)
            if let size = session.pinchedSize {
                Text("\(Int(size))")
                    .font(theme.font(.displaySemi, size: 34, relativeTo: .largeTitle))
                    .foregroundStyle(theme.onSurface)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
                    .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)
            }
            // (a sheet shows it itself)
            if !covered { ToastView(toast: Bindable(session).toast).padding(.bottom, bars && !stays ? bottomPanel : foot) }
        }
        .onChange(of: PageRoom(look: look, settings: session.store.settings, voiceOver: voiceOver, top: top + (stays && bars ? topBar : 0),
                               bottom: safe.bottom + foot + (stays && bars ? bottomPanel : 0), barTop: safe.top + topBar, barBottom: safe.bottom + bottomPanel), initial: true) { _, room in
            session.apply(look: room.look, top: room.top + 6, bottom: room.bottom, barTop: room.barTop, barBottom: room.barBottom)
        }
    }

    /// `-NPReaderShow …` (screenshots).
    private func launch() {
        guard DebugLaunch.mock else { return }
        if let json = ReaderLaunch.settings, let s = try? JSONDecoder().decode(ReaderSettings.self, from: Data(json.utf8)) { session.store.settings = s }
        Task {
            for _ in 0..<600 where session.view == nil { try? await Task.sleep(for: .milliseconds(50)) } // these machines are slow
            if ReaderLaunch.readAloud { session.listen() }
            await session.launch(ReaderLaunch.show)
        }
    }
}

/// In the scroll layout the text fades out before the status, so that both can be read.
private struct FootFade: View {
    let color: Color

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [color.opacity(0), color], startPoint: .top, endPoint: .bottom).frame(height: 24)
            color
        }
        // From above the row to the edges of the screen.
        .padding(EdgeInsets(top: -24, leading: -80, bottom: -60, trailing: -80))
        .allowsHitTesting(false)
    }
}

/// Everything that decides how the page is laid out.
private struct PageRoom: Equatable {
    let look: ReaderLook
    let settings: ReaderSettings
    let voiceOver: Bool
    let top: CGFloat
    let bottom: CGFloat
    let barTop: CGFloat
    let barBottom: CGFloat
}

extension ReaderSession {
    /// For screenshots: does what is asked, a step after the other.
    func launch(_ steps: String?) async {
        for step in (steps ?? "").split(separator: " ") {
            await launch(step: String(step))
            try? await Task.sleep(for: .milliseconds(700))
        }
    }

    private func launch(step: String) async {
        switch step {
        case "skim": skimming = true
        case "contents", "bookmarks", "notes": panel = .contents
        case "search": panel = .search
        case "display", "light", "focus": panel = .display
        case "ask": panel = .ask
        case "study": panel = .study
        case "recap": panel = .recap
        case "about": panel = .about
        case "goTo": panel = .goTo
        case "voice": panel = .voice
        case "pages": showsOriginal = true
        case "end": atTheEnd = true
        case "turn": turn(1)
        case "turnBack": turn(-1)
        case "nextChapter": if let at = contents.first(where: { $0.position > (view?.upperBound ?? 0) }) { jump(to: at.position) }
        case "goBack": goBack()
        case "listen": listen()
        case "bookmark": toggleBookmark()
        case "yellow", "green", "blue", "pink": highlightSelection(HighlightColour(rawValue: step)!)
        default:
            #if DEBUG
            if ["noafter", "head", "headword"].contains(step) { await page.probe(step); return } // TEMP-PROBE
            // "tap:180,300", "hold:60,300,200,330": a finger on the page, at points of the screen.
            let parts = step.split(separator: ":")
            let numbers = parts.last?.split(separator: ",").compactMap { Double($0) } ?? []
            if parts.count == 2, numbers.count >= 2 { await page.touch(numbers, hold: parts[0] == "hold") }
            #else
            break
            #endif
        }
    }
}
