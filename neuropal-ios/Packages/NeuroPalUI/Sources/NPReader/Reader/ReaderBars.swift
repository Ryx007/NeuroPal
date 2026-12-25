import NPCore
import NPReading
import NPTheme
import SwiftUI

/// The controls at the top: Back, the title, Search, Display options,
/// Bookmark, More.
struct TopBar: View {
    @Environment(AppNavigator.self) private var nav
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    let session: ReaderSession
    let slim: Bool
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: close) { Label("Back to the library", systemImage: "chevron.left") }
                .buttonStyle(BarButtonStyle())
            // With very large type the title gives way: it is in the contents and in About.
            if type < .accessibility2 {
                Text(session.title)
                    .font(theme.font(.displaySemi, size: 16, relativeTo: .headline))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 4)
            Group {
                Button { session.toggle(.search) } label: { Label("Search in this document", systemImage: "magnifyingglass") }
                    .buttonStyle(BarButtonStyle(chosen: session.panel == .search))
                Button { session.toggle(.display) } label: { Label("Display options", systemImage: "textformat.size") }
                    .buttonStyle(BarButtonStyle(chosen: session.panel == .display))
                Button { session.toggleBookmark() } label: {
                    Label(session.isBookmarked ? "Remove the bookmark" : "Bookmark this page", systemImage: session.isBookmarked ? "bookmark.fill" : "bookmark")
                }
                .buttonStyle(BarButtonStyle())
                Menu { more } label: { Label("More", systemImage: "ellipsis") }
                    .buttonStyle(BarButtonStyle())
            }
            .disabled(session.phase != .reading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, slim ? 0 : 2)
        .background(theme.surfaceContainer.ignoresSafeArea(edges: [.top, .horizontal]))
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
    }

    @ViewBuilder
    private var more: some View {
        Button { session.panel = .recap } label: { Label("Catch me up", systemImage: "arrow.uturn.backward.circle") }
        Button { session.panel = .ask } label: { Label("Ask about this document", systemImage: "bubble.left.and.text.bubble.right") }
        Button { session.panel = .study } label: { Label("Study", systemImage: "graduationcap") }
        if session.hasOriginalPages {
            Button { session.showsOriginal.toggle() } label: {
                Label(session.showsOriginal ? "Flowing text" : "Original pages", systemImage: session.showsOriginal ? "text.alignleft" : "doc.richtext")
            }
        }
        Button { session.panel = .goTo } label: { Label("Go to page…", systemImage: "arrow.right.to.line") }
        Button { session.panel = .about } label: { Label("About this document", systemImage: "info.circle") }
        Divider()
        Button { nav.open(.calm) } label: { Label("Calming steps", systemImage: "leaf") }
    }
}

/// The controls at the bottom: where you are, the slider over the whole
/// document, Contents and Listen. Slim, it is one row that stays.
struct SkimPanel: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    let session: ReaderSession
    let slim: Bool

    var body: some View {
        Group {
            if slim {
                HStack(spacing: 4) {
                    contents
                    turnButton(-1)
                    PageSlider(session: session)
                    turnButton(1)
                    StatusLine(session: session, color: theme.onSurfaceVariant)
                    ListenButton(session: session, look: nil, size: 44)
                }
                .padding(.horizontal, 8)
            } else {
                VStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(session.chapterTitle.isEmpty ? session.title : session.chapterTitle)
                            .font(theme.font(.bodyMedium, size: 15, relativeTo: .callout))
                            .foregroundStyle(theme.onSurface)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(pageOf)
                            .font(theme.secondLine)
                            .foregroundStyle(theme.onSurfaceVariant)
                            .monospacedDigit()
                            .fixedSize()
                    }
                    .padding(.horizontal, 8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(session.spokenPlace)
                    PageSlider(session: session)
                    ZStack {
                        BackChip(session: session)
                        HStack {
                            contents
                            Spacer()
                            ListenButton(session: session, look: nil, size: 52)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 14)
                .padding(.bottom, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .background(theme.surfaceContainer.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .overlay(alignment: .top) { theme.hairline.frame(height: 0.5) }
        .disabled(session.phase != .reading)
    }

    /// "12 of 210"
    private var pageOf: String { session.book.map { "\(session.pageLabel) of \($0.pages.last)" } ?? "" }

    private var contents: some View {
        Button { session.toggle(.contents) } label: { Label("Contents", systemImage: "list.bullet") }
            .buttonStyle(BarButtonStyle(chosen: session.panel == .contents))
    }

    private func turnButton(_ by: Int) -> some View {
        Button { session.press(.turn(by)) } label: { Label(by < 0 ? "Previous page" : "Next page", systemImage: by < 0 ? "arrow.left" : "arrow.right") }
            .buttonStyle(BarButtonStyle())
    }
}

/// The line over the whole document. While it is dragged a bubble says
/// chapter and page; the page goes there when it is let go.
struct PageSlider: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    @State private var dragged: Double?
    /// Let go there: it stays until the page has arrived.
    @State private var landing: Double?

    var body: some View {
        GeometryReader { geo in
            let thumb: CGFloat = 22
            let width = max(1, geo.size.width - thumb)
            let at = dragged ?? landing ?? session.fraction
            ZStack(alignment: .leading) {
                Capsule().fill(theme.onSurface.opacity(0.16)).frame(height: 4).padding(.horizontal, thumb / 2)
                Capsule().fill(theme.accentText).frame(width: max(4, width * at), height: 4).padding(.leading, thumb / 2)
                if let back = session.backFraction {
                    // Where they were reading.
                    Rectangle().fill(theme.onSurface).frame(width: 2, height: 14).offset(x: thumb / 2 + width * back - 1)
                }
                Circle()
                    .fill(theme.accentText)
                    .overlay(Circle().strokeBorder(theme.surfaceContainer, lineWidth: 3))
                    .frame(width: dragged == nil ? thumb : thumb + 6, height: dragged == nil ? thumb : thumb + 6)
                    .offset(x: width * at - (dragged == nil ? 0 : 3))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) { if let dragged { bubble(dragged, geo.size.width, thumb / 2 + width * dragged) } }
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                dragged = min(1, max(0, (g.location.x - thumb / 2) / width))
            }.onEnded { _ in
                if let dragged, let t = session.book?.timeline { session.jump(to: t.position(atFraction: dragged)) }
                landing = dragged
                dragged = nil
            })
        }
        .frame(height: 48)
        .onChange(of: session.fraction) { landing = nil }
        .task(id: landing) {
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { landing = nil }
        }
        .accessibilityElement()
        .accessibilityLabel("Place in the document")
        .accessibilityValue(session.spokenPlace)
        .accessibilityAdjustableAction { session.press(.turn($0 == .increment ? 1 : -1)) }
    }

    private func bubble(_ fraction: Double, _ width: CGFloat, _ x: CGFloat) -> some View {
        let book = session.book
        let position = book?.timeline.position(atFraction: fraction) ?? 0
        return VStack(spacing: 2) {
            if let title = book?.chapterTitle(at: position) {
                Text(title).font(theme.font(.bodyMedium, size: 14, relativeTo: .subheadline)).lineLimit(2).multilineTextAlignment(.center)
            }
            Text(book?.pages.text(at: position) ?? "").font(theme.footnote).monospacedDigit()
        }
        .foregroundStyle(theme.surface)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: 220)
        .background(theme.onSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .fixedSize()
        .modifier(AboveThumb(x: x, width: width))
        .allowsHitTesting(false)
    }

    /// Over the thumb, but never past the edges.
    private struct AboveThumb: ViewModifier {
        let x: CGFloat
        let width: CGFloat
        @State private var size = CGSize.zero

        func body(content: Content) -> some View {
            content
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .offset(x: min(max(0, x - size.width / 2), max(0, width - size.width)), y: -size.height - 2)
        }
    }
}

// MARK: - While reading

/// One quiet line: a tap shows the next thing (page, time left, percent, nothing).
struct StatusLine: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let color: Color

    var body: some View {
        Button { session.nextStatus() } label: {
            Text(session.preparing.map { "Preparing: \($0) %" } ?? session.status)
                .font(theme.footnote)
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minWidth: 48, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(session.status.isEmpty ? "Page and time" : session.status.hasPrefix("Page") ? session.spokenPlace : session.status)
        .accessibilityHint("Shows the next: page, time left, percent, nothing")
    }
}

/// Listen, always at the same place. On the page it takes the page's
/// colours, in the bars it is the one filled button.
struct ListenButton: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let look: ReaderLook?
    var size: CGFloat = 48

    var body: some View {
        let playing = session.player.isPlaying && session.isListening
        Button { session.toggleVoice() } label: {
            Image(systemName: playing ? "pause.fill" : "headphones")
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(look?.link ?? theme.accentInk)
                .frame(width: size, height: size)
                .background(Circle().fill(look.map { $0.link.opacity(0.13) } ?? theme.accentFill))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(playing ? "Pause" : "Listen")
    }
}

/// "Back to page 12": there as long as the document is open, or until used.
struct BackChip: View {
    let session: ReaderSession
    var compact = false
    /// The page's colour; nil in the bars.
    var ink: Color?

    var body: some View {
        if let page = session.backPage {
            Button { session.goBack() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .semibold))
                    Text(compact ? page : "Back to page \(page)").lineLimit(1)
                }
            }
            .buttonStyle(ChipStyle(ink: ink))
            .accessibilityLabel("Back to page \(page)")
        }
    }
}

/// A small offer on the page.
struct ChipStyle: ButtonStyle {
    @Environment(\.npTheme) private var theme
    /// The page's colour; nil in the bars.
    var ink: Color?

    func makeBody(configuration: Configuration) -> some View {
        let color = ink ?? theme.selectedInk
        configuration.label
            .font(theme.font(.bodySemi, size: 14, relativeTo: .subheadline))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(ink.map { $0.opacity(configuration.isPressed ? 0.22 : 0.13) } ?? theme.selected, in: Capsule())
            .frame(minHeight: 48)
            .contentShape(Capsule())
            .hoverEffect(.highlight)
    }
}

/// Under the page: the status at the left, an offer beside it when there is
/// one, Listen at the right; while listening the listen bar below them. The
/// text is laid out above all this, so nothing ever covers it.
struct FootView: View {
    let session: ReaderSession
    let look: ReaderLook
    /// The bars that stay show the status and Listen already.
    let chipsOnly: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !chipsOnly || hasChip {
                HStack(spacing: 8) {
                    if !chipsOnly { StatusLine(session: session, color: look.dim) }
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        chip(compact: false)
                        chip(compact: true)
                    }
                    if !chipsOnly, !session.isListening { ListenButton(session: session, look: look) }
                }
                .padding(.leading, 20)
                .padding(.trailing, 14)
                .frame(minHeight: 48)
            }
            if session.isListening { ListenBar(session: session) }
        }
    }

    private var hasChip: Bool { session.voiceIsElsewhere || session.backPage != nil || session.offersRecap }

    @ViewBuilder
    private func chip(compact: Bool) -> some View {
        if session.voiceIsElsewhere {
            Button { session.backToTheVoice() } label: { Label(compact ? "Voice" : "Back to the voice", systemImage: "waveform") }
                .buttonStyle(ChipStyle(ink: look.link))
                .accessibilityLabel("Back to the voice")
        } else if session.backPage != nil {
            BackChip(session: session, compact: compact, ink: look.link)
        } else if session.offersRecap {
            Button {
                session.offersRecap = false
                session.panel = .recap
            } label: { Label("Catch me up", systemImage: "arrow.uturn.backward.circle") }
                .buttonStyle(ChipStyle(ink: look.link))
        }
    }
}
