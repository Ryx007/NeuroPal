import NPCore
import NPReading
import NPTheme
import SwiftUI

// A document in the library: as a cover, as a row, and as the one to go on
// with. Each is one element for a screen reader, with its menu as actions.

/// A thin line: how far.
struct ProgressLine: View {
    @Environment(\.npTheme) private var theme
    let part: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.onSurface.opacity(0.14))
                Capsule().fill(theme.accentText).frame(width: max(3, geo.size.width * min(1, max(0, part))))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// Everything that can be done with a document: `⋯`, and press and hold.
struct DocumentMenu: View {
    let document: NPDocument
    let act: (DocumentAction) -> Void
    private let copies = OfflineCopies.shared

    var body: some View {
        Button { act(.open) } label: { Label("Open", systemImage: "book") }
        if document.status == .failed {
            Button { act(.processAgain) } label: { Label("Try again", systemImage: "arrow.clockwise") }
        } else {
            Button { act(.listen) } label: { Label("Listen", systemImage: "headphones") }
            if !document.status.isProcessing { Button { act(.ask) } label: { Label("Ask about it", systemImage: "text.bubble") } }
        }
        Button { act(.details) } label: { Label("Details", systemImage: "info.circle") }
        Button { act(.rename) } label: { Label("Rename", systemImage: "pencil") }
        if document.status != .failed {
            Button { act(.finished(!document.isFinished)) } label: {
                Label(document.isFinished ? "Mark as unread" : "Mark as finished", systemImage: document.isFinished ? "circle" : "checkmark.circle")
            }
            let kept = copies.kept.contains(document.id)
            Button { act(.keep(!kept)) } label: { Label(kept ? "Don’t keep on this device" : "Keep on this device", systemImage: kept ? "arrow.down.circle.dotted" : "arrow.down.circle") }
        }
        Divider()
        Button(role: .destructive) { act(.delete) } label: { Label("Delete", systemImage: "trash") }
    }
}

private struct MoreButton: View {
    @Environment(\.npTheme) private var theme
    let document: NPDocument
    let act: (DocumentAction) -> Void

    var body: some View {
        Menu { DocumentMenu(document: document, act: act) } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.onSurfaceVariant).frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(document.title)")
    }
}

private extension View {
    /// One element, whose actions are the menu.
    func document(_ d: NPDocument, chosen: Bool?, _ act: @escaping (DocumentAction) -> Void, wordsPerMinute: Double) -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(d.spoken(wordsPerMinute: wordsPerMinute))
            .accessibilityAddTraits(chosen == true ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { act(.open) }
            .accessibilityActions { if chosen == nil { DocumentMenu(document: d, act: act) } }
    }
}

private extension NPDocument {
    func spoken(wordsPerMinute: Double) -> String {
        let state: String? = status == .failed ? "Couldn’t be read: \(failureText)" : status.isProcessing ? preparingText : placeText(wordsPerMinute: wordsPerMinute) ?? "Not started"
        return [title, byline.isEmpty ? nil : byline, state].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The tick of a chosen document: a shape, not only a colour.
private struct ChosenMark: View {
    @Environment(\.npTheme) private var theme
    let on: Bool

    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 26, weight: .semibold))
            .foregroundStyle(on ? theme.accentInk : theme.onSurface, on ? theme.accentFill : theme.onSurface)
            .background(Circle().fill(theme.surface).padding(1))
            .accessibilityHidden(true)
    }
}

struct CoverCell: View {
    @Environment(\.npTheme) private var theme
    @Environment(AppPreferences.self) private var prefs
    let document: NPDocument
    /// While several are being chosen: whether this one is.
    let chosen: Bool?
    let act: (DocumentAction) -> Void

    private var dimmed: Bool { document.status.isProcessing || document.status == .failed }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { act(.open) } label: {
                CoverImage(document: document)
                    .opacity(dimmed ? 0.4 : 1)
                    .overlay {
                        if document.status.isProcessing {
                            Text(document.preparingText).font(theme.font(.bodySemi, size: 14, relativeTo: .footnote)).monospacedDigit().foregroundStyle(theme.onSurface)
                                .padding(.horizontal, 10).padding(.vertical, 6).background(theme.surface, in: Capsule())
                        }
                    }
                    .overlay(alignment: .topLeading) { if let chosen { ChosenMark(on: chosen).padding(8) } }
            }
            .buttonStyle(.plain)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.title).font(theme.font(.bodySemi, size: 15, relativeTo: .subheadline)).foregroundStyle(theme.onSurface).lines(2)
                    if !document.byline.isEmpty { Text(document.byline).font(theme.footnote).foregroundStyle(theme.onSurfaceVariant).lines(1) }
                    if document.status == .failed {
                        Text(document.failureText).font(theme.footnote).foregroundStyle(theme.onSurface).lines(3)
                        if chosen == nil { Button("Try again") { act(.processAgain) }.buttonStyle(.npText) }
                    } else if document.isFinished {
                        Label("Finished", systemImage: "checkmark").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                    } else if !document.status.isProcessing, let part = document.readingProgress, part > 0 {
                        ProgressLine(part: part).padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { act(.open) }
                if chosen == nil { MoreButton(document: document, act: act).padding(.top, -10).padding(.trailing, -10) }
            }
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contextMenu { if chosen == nil { DocumentMenu(document: document, act: act) } }
        .document(document, chosen: chosen, act, wordsPerMinute: prefs.wordsPerMinute)
    }
}

struct DocumentRow: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(AppPreferences.self) private var prefs
    let document: NPDocument
    let chosen: Bool?
    let act: (DocumentAction) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let chosen { ChosenMark(on: chosen) }
            if !textSize.isAccessibilitySize || chosen == nil {
                CoverImage(document: document).frame(width: 48).opacity(document.status.isProcessing || document.status == .failed ? 0.4 : 1)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(document.title).font(theme.font(.bodySemi, size: 16, relativeTo: .body)).foregroundStyle(theme.onSurface).lines(3)
                if !document.byline.isEmpty { Text(document.byline).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lines(1) }
                Text(state).font(theme.secondLine).monospacedDigit().foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
                if document.status == .failed, chosen == nil { Button("Try again") { act(.processAgain) }.buttonStyle(.npText) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chosen == nil { MoreButton(document: document, act: act) }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture { act(.open) }
        .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
        .contextMenu { if chosen == nil { DocumentMenu(document: document, act: act) } }
        .document(document, chosen: chosen, act, wordsPerMinute: prefs.wordsPerMinute)
    }

    private var state: String {
        if document.status == .failed { return document.failureText }
        if document.status.isProcessing { return document.preparingText }
        return [document.type.label, document.placeText(wordsPerMinute: prefs.wordsPerMinute)].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The book to go on with: the one raised thing in the library.
struct ContinueCard: View {
    @Environment(\.npTheme) private var theme
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(AppPreferences.self) private var prefs
    let document: NPDocument
    let chapter: String?
    let open: (NPDocument, Opening) -> Void

    var body: some View {
        let place = [chapter, document.placeText(wordsPerMinute: prefs.wordsPerMinute)].compactMap { $0 }.joined(separator: ", ")
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            CoverImage(document: document).frame(width: 96).onTapGesture { open(document, .read) }
            VStack(alignment: .leading, spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Continue reading").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
                    Text(document.title).font(theme.sectionTitle).foregroundStyle(theme.onSurface).lines(3)
                    if !document.byline.isEmpty { Text(document.byline).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lines(1) }
                    if !place.isEmpty { Text(place).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant).lines(2) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                NPFlowLayout(spacing: 10, lineSpacing: 8) {
                    Button("Read") { open(document, .read) }.buttonStyle(.npPrimary)
                    Button { open(document, .listen) } label: { Label("Listen", systemImage: "headphones") }.buttonStyle(.npSecondary)
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .npPanel()
    }
}
