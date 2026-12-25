import Foundation
import NPCore
import NPReading
import Observation

/// Search in the open document. What was looked for and found stays while
/// the document is open.
@MainActor
@Observable
final class ReaderSearch {
    struct Hit: Identifiable, Equatable, Sendable {
        let id: Int
        /// Positions, both included.
        let start: Int
        let end: Int
        let before: String
        let match: String
        let after: String
    }

    enum Phase: Equatable { case idle, searching, done, failed(String) }

    var query = ""
    private(set) var hits: [Hit] = []
    private(set) var phase: Phase = .idle
    /// There are more than are shown.
    private(set) var more = false
    /// Only the chapters on this device were searched.
    private(set) var isPartial = false
    /// The one gone to last.
    var chosen: Int?
    @ObservationIgnored private var index: [String]?
    @ObservationIgnored private var done = ""

    /// Another text: what was found is no longer true.
    func reset() {
        index = nil
        hits = []
        done = ""
        phase = .idle
        chosen = nil
    }

    func run(in session: ReaderSession) async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q != done else { return }
        guard !ReadingText.searchQuery(q).isEmpty, let loaded = session.loaded else {
            reset()
            return
        }
        phase = .searching
        let found: (hits: [Hit], more: Bool, partial: Bool)
        if let text = loaded.book.text {
            if index == nil { index = await Task.detached(priority: .userInitiated) { ReadingText.searchIndex(text.words) }.value }
            guard let index, !Task.isCancelled else { return }
            found = await Task.detached(priority: .userInitiated) { (Self.find(q, index, text.words) { $0 }, false, false) }.value
        } else {
            do {
                let r = try await session.api.epubSearch(documentID: session.documentID, query: q)
                found = (r.hits.enumerated().map { i, h in
                    Hit(id: i, start: ReadingPosition.pack(chapter: h.chapter, word: h.start), end: ReadingPosition.pack(chapter: h.chapter, word: h.end),
                        before: h.before, match: h.match, after: h.after)
                }, r.more, false)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                found = await Self.onDevice(q, session.content, loaded)
            }
        }
        guard !Task.isCancelled else { return }
        done = q
        hits = found.hits
        more = found.more || found.hits.count >= 200
        isPartial = found.partial
        chosen = nil
        phase = .done
    }

    private nonisolated static func find(_ q: String, _ index: [String], _ words: [String], _ position: (Int) -> Int) -> [Hit] {
        ReadingText.search(index, for: ReadingText.searchQuery(q)).enumerated().map { i, h in
            let s = ReadingText.snippet(words, start: h.start, end: h.end)
            return Hit(id: i, start: position(h.start), end: position(h.end), before: s.before, match: s.match, after: s.after)
        }
    }

    /// Without the server: the chapters of the book that are here.
    private nonisolated static func onDevice(_ q: String, _ content: ReaderContent, _ loaded: ReaderContent.Loaded) async -> (hits: [Hit], more: Bool, partial: Bool) {
        var hits: [Hit] = []
        var missing = false
        for c in loaded.files.indices where hits.count < 200 {
            guard let words = content.savedWords(c)?.words else {
                missing = true
                continue
            }
            hits += find(q, ReadingText.searchIndex(words), words) { ReadingPosition.pack(chapter: c, word: $0) }
        }
        return (hits.enumerated().map { Hit(id: $0, start: $1.start, end: $1.end, before: $1.before, match: $1.match, after: $1.after) }, false, missing)
    }
}
