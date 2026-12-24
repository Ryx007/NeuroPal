import NPCore
import NPReading
import NPTheme
import SwiftUI

/// About a document: in the reader and in the library.
struct DocumentDetails: View {
    @Environment(\.npTheme) private var theme
    let document: NPDocument
    /// How many pages the reader counts, when it is open.
    var pages: Int?
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHead(title: "About this document", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 16) {
                        CoverImage(document: document).frame(width: 84)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(document.title).font(theme.sectionTitle).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
                            if !document.byline.isEmpty { Text(document.byline).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
                        }
                    }
                    DocumentFacts(document: document, pages: pages)
                    KeepToggle(document: document)
                }
                .padding(20)
            }
        }
    }
}

private struct KeepToggle: View {
    @Environment(\.npTheme) private var theme
    @Environment(AppSession.self) private var session
    let document: NPDocument
    private let copies = OfflineCopies.shared

    var body: some View {
        Toggle(isOn: Binding(get: { copies.kept.contains(document.id) }, set: { copies.keep(document, $0, session.api) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep on this device").font(theme.bodyFont).foregroundStyle(theme.onSurface)
                Text(state).font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant)
            }
        }
        .tint(theme.accentFill)
        .frame(minHeight: 48)
        .task { await copies.refresh() }
    }

    private var state: String {
        if copies.saving.contains(document.id) { return "Saving it now" }
        if copies.complete.contains(document.id) { return "Opens without a connection" }
        return copies.kept.contains(document.id) ? "Not all here yet. It goes on when you’re online." : "To read it without a connection"
    }
}

/// What there is to know about it, a line each.
private struct DocumentFacts: View {
    @Environment(\.npTheme) private var theme
    @Environment(AppPreferences.self) private var prefs
    let document: NPDocument
    let pages: Int?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(facts, id: \.name) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(fact.name).foregroundStyle(theme.onSurfaceVariant)
                    Spacer(minLength: 0)
                    Text(fact.value).foregroundStyle(theme.onSurface).multilineTextAlignment(.trailing)
                }
                .font(theme.bodyFont)
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) { theme.hairline.frame(height: 0.5) }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var facts: [(name: String, value: String)] {
        let d = document
        var out: [(String, String)] = [("Type", d.type.label)]
        if d.authors.count > 1 { out.append(("Authors", d.authors.joined(separator: ", "))) }
        if let n = pages ?? d.pageCount, n > 0 { out.append(("Pages", n.formatted())) }
        if let words = d.wordCount, words > 0 {
            out.append(("Reading time", "\(ReadingStatus.duration(words: Double(words), wordsPerMinute: prefs.wordsPerMinute)) at \(Int(prefs.wordsPerMinute)) words a minute"))
        }
        if let place = d.placeText(wordsPerMinute: prefs.wordsPerMinute) { out.append(("Place", place)) }
        if let at = d.lastReadAt { out.append(("Last read", at.formatted(date: .abbreviated, time: .shortened))) }
        if let at = d.finishedAt { out.append(("Finished", at.formatted(date: .abbreviated, time: .omitted))) }
        if let at = d.createdAt { out.append(("Added", at.formatted(date: .abbreviated, time: .omitted))) }
        return out
    }
}
