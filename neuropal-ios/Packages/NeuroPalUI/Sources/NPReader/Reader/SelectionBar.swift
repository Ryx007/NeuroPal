import NPCore
import NPReading
import NPTheme
import SwiftUI
import UIKit

/// Over the page while words are selected, or when a highlight was tapped:
/// four colours, Note, Ask, Copy, More. Above the words, or below them when
/// there is no room above.
struct SelectionLayer: View {
    let session: ReaderSession
    let look: ReaderLook
    let safe: EdgeInsets
    @State private var size = CGSize(width: 320, height: 110)

    var body: some View {
        GeometryReader { geo in
            if session.phase == .reading, !session.skimming, let box = place {
                SelectionBar(session: session, dark: look.page.dark)
                    .frame(maxWidth: min(430, geo.size.width - safe.leading - safe.trailing - 20))
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .position(position(box, in: geo))
                    .transition(.opacity)
            }
        }
        // The page's own coordinates: from the corner of the screen.
        .ignoresSafeArea(.container, edges: [.top, .horizontal])
    }

    /// Nil: no bar. A selection without a box (scrolled away) keeps it in the middle.
    private var place: PageBox? {
        if let s = session.selection { return s.box ?? PageBox(left: 0, top: 300, right: 300, bottom: 320) }
        return session.openMark.map { $0.box ?? PageBox(left: 0, top: 300, right: 300, bottom: 320) }
    }

    private func position(_ box: PageBox, in geo: GeometryProxy) -> CGPoint {
        let w = size.width / 2
        let h = size.height / 2
        let x = min(max((box.left + box.right) / 2, safe.leading + w + 10), geo.size.width - safe.trailing - w - 10)
        let above = box.top - 14 - h
        // (the handles hang 24 points under the last line)
        let below = box.bottom + 34 + h
        let floor = geo.size.height - h - 60
        // Over the words only when they fill the page.
        let y = above - h >= safe.top + 4 ? above : below <= floor ? below : min(max(geo.size.height / 2, safe.top + h + 4), floor)
        return CGPoint(x: x, y: y)
    }
}

struct SelectionBar: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let dark: Bool

    private var mark: ReadingAnnotation? { session.selection == nil ? session.openMark.flatMap { session.mark($0.id) } : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let note = mark?.note, !note.isEmpty {
                Text(note)
                    .font(theme.font(.body, size: 15, relativeTo: .callout))
                    .foregroundStyle(theme.onSurface)
                    .lineLimit(5)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }
            HStack(spacing: 0) {
                ForEach(HighlightColour.allCases) { color in
                    Button { pick(color) } label: {
                        ColourMark(color: color, dark: dark, size: 30, chosen: mark?.color == color)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mark == nil ? "Highlight in \(color.rawValue)" : color.label)
                    .accessibilityAddTraits(mark?.color == color ? .isSelected : [])
                }
                if let mark {
                    Button { session.delete(mark) } label: {
                        Image(systemName: "trash").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.onSurface).frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mark.note.isEmpty ? "Remove the highlight" : "Remove the highlight and its note")
                }
            }
            theme.hairline.frame(height: 0.5)
            // With large type these wrap; nothing is cut.
            NPFlowLayout(spacing: 0, lineSpacing: 0) {
                word("Note", "square.and.pencil") { note() }
                word("Ask", "bubble.left.and.text.bubble.right") { ask() }
                word("Copy", "doc.on.doc") {
                    UIPasteboard.general.string = text
                    done("Copied.")
                }
                Menu { more } label: { label("More", "ellipsis") }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: theme.isSignal ? min(20, theme.radiusControl) : 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.isSignal ? min(20, theme.radiusControl) : 20, style: .continuous).strokeBorder(theme.outlineVariant, lineWidth: 1))
        .shadow(color: theme.shadowColor.opacity(theme.isLight ? 0.18 : 0.5), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(mark == nil ? "Selected words" : "Highlight")
        .accessibilityAction(.escape) { session.closeBars() }
    }

    private var text: String { mark?.excerpt ?? session.selectedText }

    private func word(_ title: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { label(title, symbol) }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            Text(title)
        }
        .font(theme.font(.bodyMedium, size: 15, relativeTo: .callout))
        .foregroundStyle(theme.onSurface)
        .padding(.horizontal, 11)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .hoverEffect(.highlight)
    }

    @ViewBuilder
    private var more: some View {
        Button { readFromHere() } label: { Label("Read from here", systemImage: "headphones") }
        Button {
            session.study.explain(text, in: session)
            session.panel = .study
            session.closeBars()
        } label: { Label("Explain this", systemImage: "lightbulb") }
        Button {
            session.search.query = String(text.split(separator: " ").prefix(8).joined(separator: " "))
            session.panel = .search
            session.closeBars()
        } label: { Label("Search in this document", systemImage: "magnifyingglass") }
        Button { lookUp() } label: { Label("Look up", systemImage: "character.book.closed") }
        ShareLink(item: "“\(text)”\n\(session.title)") { Label("Share", systemImage: "square.and.arrow.up") }
    }

    private func pick(_ color: HighlightColour) {
        if let mark { session.recolour(mark.id, color) } else { session.highlightSelection(color) }
    }

    private func note() {
        if let mark {
            session.openMark = nil
            session.panel = .note(mark.id)
        } else if let id = session.highlightSelection(.yellow) {
            session.panel = .note(id)
        }
    }

    private func ask() {
        session.ask.quote = text
        session.panel = .ask
        session.closeBars()
    }

    private func readFromHere() {
        guard let book = session.book else { return }
        let start = mark?.wordStart ?? session.selection.map { book.position(chapter: $0.chapter, word: $0.start) }
        session.closeBars()
        if let start { session.startVoice(at: start) }
    }

    private func lookUp() {
        let term = text
        session.closeBars()
        guard let top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return }
        var from = top
        while let next = from.presentedViewController { from = next }
        from.present(UIReferenceLibraryViewController(term: term), animated: true)
    }

    private func done(_ message: String) {
        session.closeBars()
        session.say(message)
    }
}
