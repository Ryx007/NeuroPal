import NPCore
import NPReading
import NPTheme
import SwiftUI

/// Why there is nothing to read, in one sentence, and what can be done.
struct StopView: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let why: ReaderSession.Stop
    let look: ReaderLook
    let close: () -> Void

    var body: some View {
        StateBox(look: look, close: close) {
            Text(message)
                .font(theme.font(.bodyMedium, size: 18, relativeTo: .title3))
                .foregroundStyle(look.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if case .unreadable = why {
                Text("If it is a scan, a copy with a text layer will work better.")
                    .font(theme.bodyFont)
                    .foregroundStyle(look.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch why {
            case .unreadable: Button("Process again") { session.processAgain() }.buttonStyle(.npPrimary)
            case .notHere, .other: Button("Try again") { session.reopen() }.buttonStyle(.npPrimary)
            }
        }
    }

    private var message: String {
        switch why {
        case .notHere: return "This document isn’t on this device yet. Connect once to open it."
        case .unreadable(let reason): return reason
        case .other(let reason): return reason
        }
    }
}

/// Grey lines after a moment; after two seconds a word, and the way back.
struct OpeningView: View {
    @Environment(\.npTheme) private var theme
    let look: ReaderLook
    let close: () -> Void
    @State private var waited = 0

    var body: some View {
        Group {
            if waited < 2 {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach([0.92, 1, 0.96, 0.98, 0.6], id: \.self) { w in
                        Capsule().fill(look.dim.opacity(0.22)).frame(height: 10).scaleEffect(x: w, anchor: .leading)
                    }
                }
                .frame(maxWidth: 560)
                .padding(28)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 40)
                .opacity(Double(waited))
            } else {
                StateBox(look: look, close: close) { Text("Opening…").font(theme.bodyFont).foregroundStyle(look.dim) }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(140))
            waited = 1
            try? await Task.sleep(for: .seconds(2))
            waited = 2
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Opening")
    }
}

struct PreparingView: View {
    @Environment(\.npTheme) private var theme
    let percent: Int?
    let look: ReaderLook
    let close: () -> Void

    var body: some View {
        StateBox(look: look, close: close) {
            ProgressView(value: Double(percent ?? 0), total: 100).tint(look.link).frame(maxWidth: 240)
            Text(percent.map { "Preparing: \($0) %" } ?? "Preparing")
                .font(theme.font(.bodyMedium, size: 18, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(look.text)
            Text("It opens by itself as soon as there is text.")
                .font(theme.bodyFont)
                .foregroundStyle(look.dim)
                .multilineTextAlignment(.center)
        }
    }
}

/// In the middle of the page, with the way back where it always is.
private struct StateBox<Content: View>: View {
    let look: ReaderLook
    let close: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "chevron.left").font(.system(size: 20, weight: .medium)).foregroundStyle(look.text).frame(width: 48, height: 48).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to the library")
                Spacer()
            }
            .padding(4)
            Spacer()
            VStack(spacing: 20) { content }
                .frame(maxWidth: 420)
                .padding(.horizontal, 28)
            Spacer()
            Spacer()
        }
    }
}

/// The quiet last page.
struct EndView: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession
    let look: ReaderLook
    let close: () -> Void

    var body: some View {
        ZStack {
            look.background.ignoresSafeArea()
            VStack(spacing: 22) {
                Text("You finished “\(session.title)”.")
                    .font(theme.font(.displaySemi, size: 24, relativeTo: .title2))
                    .foregroundStyle(look.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 6) {
                    Button("Back to the library", action: close).buttonStyle(.npPrimary)
                    quiet("Study") { session.panel = .study }
                    quiet("Read again") { session.readAgain() }
                }
            }
            .frame(maxWidth: 420)
            .padding(.horizontal, 28)
        }
        // A swipe back leads to the last page again.
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 24).onEnded { if $0.translation.width > 40 { session.atTheEnd = false } })
        .accessibilityAction(named: "Back to the last page") { session.atTheEnd = false }
    }

    private func quiet(_ title: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(theme.font(.bodySemi, size: 16, relativeTo: .body)).foregroundStyle(look.link).frame(minWidth: 160, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Catch me up

/// A reminder of what came before this place, and nothing after it.
@MainActor
@Observable
final class RecapModel {
    enum Phase: Equatable {
        case idle, asking
        case ready(Recap)
        /// Without a connection: the last sentences before the place.
        case fromHere([String], why: String)
    }

    private(set) var phase: Phase = .idle
    /// The place it is about.
    @ObservationIgnored private var about: Int?

    func ask(_ session: ReaderSession) async {
        let position = session.place.position
        // The same place again costs nothing.
        if let about, abs(about - position) < 50, case .ready = phase { return }
        phase = .asking
        let (chapter, word) = ReadingPosition.unpack(position)
        do {
            let r = try await session.api.recap(documentID: session.documentID, chapter: session.isEpub ? chapter : nil, word: session.isEpub ? word : position)
            about = position
            phase = .ready(r)
        } catch is CancellationError {
            phase = .idle
        } catch {
            let why: String
            switch error as? APIError {
            case .server(status: 422, _): why = "There is too little before this page for a recap."
            case .offline: why = "You’re offline. These are the last sentences before this page."
            default: why = "\(ReaderCopy.problem(error)) These are the last sentences before this page."
            }
            phase = .fromHere(await before(position, session), why: why)
        }
    }

    private func before(_ position: Int, _ session: ReaderSession) async -> [String] {
        guard let loaded = session.loaded else { return [] }
        let words: [String]
        let flow: ReadingFlow
        let at: Int
        if let text = loaded.book.text {
            (words, flow, at) = (text.words, text.flow, position)
        } else {
            let (chapter, word) = ReadingPosition.unpack(position)
            guard let c = try? await session.content.words(chapter, loaded) else { return [] }
            (words, flow, at) = (c.words, c.flow, word)
        }
        var out: [String] = []
        var i = min(at, words.count) - 1
        while i >= 0, out.count < 4 {
            let s = flow.sentence(at: i)
            if s.count > 3 { out.insert(words[s.lowerBound...min(s.upperBound, words.count - 1)].joined(separator: " "), at: 0) }
            i = s.lowerBound - 1
        }
        return out
    }
}

struct RecapPanel: View {
    @Environment(\.npTheme) private var theme
    let session: ReaderSession

    var body: some View {
        VStack(spacing: 0) {
            PanelHead(title: "Catch me up") { session.panel = nil }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
        }
        .task { await session.recap.ask(session) }
    }

    @ViewBuilder
    private var content: some View {
        switch session.recap.phase {
        case .idle, .asking:
            WaitingLines(text: "Reading what came before this page")
        case .ready(let r):
            if !r.where.isEmpty { Text(r.where).font(theme.font(.bodySemi, size: 18, relativeTo: .title3)).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true) }
            ForEach(Array(r.points.enumerated()), id: \.offset) { _, p in point(p) }
            if !r.terms.isEmpty {
                Text("You will meet again").font(theme.sectionTitle).foregroundStyle(theme.onSurface).padding(.top, 8).accessibilityAddTraits(.isHeader)
                ForEach(r.terms, id: \.term) { t in
                    (Text(t.term).font(theme.font(.bodySemi, size: 16, relativeTo: .body)) + Text(": \(t.meaning)"))
                        .font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true)
                }
            }
            highlights
            Text("Only from what comes before this page.").font(theme.footnote).foregroundStyle(theme.onSurfaceVariant)
        case .fromHere(let sentences, let why):
            Text(why).font(theme.bodyFont).foregroundStyle(theme.onSurfaceVariant).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(sentences.enumerated()), id: \.offset) { _, s in Text(s).font(theme.bodyFont).foregroundStyle(theme.onSurface).fixedSize(horizontal: false, vertical: true) }
            highlights
        }
    }

    /// The person's own last marks before the place.
    @ViewBuilder
    private var highlights: some View {
        let marks = session.marks.live.filter { $0.kind == .highlight && $0.wordStart <= session.place.position }.suffix(3)
        if !marks.isEmpty {
            Text("What you marked").font(theme.sectionTitle).foregroundStyle(theme.onSurface).padding(.top, 8).accessibilityAddTraits(.isHeader)
            ForEach(marks) { point($0.excerpt) }
        }
    }

    private func point(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("•").foregroundStyle(theme.accentText).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(theme.bodyFont)
        .foregroundStyle(theme.onSurface)
    }
}

/// Grey lines while an answer is written; a word after two seconds, how long after ten.
struct WaitingLines: View {
    @Environment(\.npTheme) private var theme
    let text: String
    var cancel: (() -> Void)?
    @State private var seconds = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach([1.0, 0.94, 0.98, 0.6], id: \.self) { w in
                Capsule().fill(theme.onSurface.opacity(0.1)).frame(height: 12).frame(maxWidth: .infinity).scaleEffect(x: w, anchor: .leading)
            }
            if seconds >= 2 { Text(seconds >= 10 ? "\(text): \(seconds) seconds so far. It can take a minute." : "\(text)…").font(theme.secondLine).foregroundStyle(theme.onSurfaceVariant) }
            if seconds >= 10, let cancel { Button("Stop", action: cancel).buttonStyle(.npText) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled { seconds += 1 }
            }
        }
    }
}
