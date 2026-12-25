import Foundation
import NPReading

/// What the library shows (docs/READER-UX.md §8).
public enum LibraryFilter: String, CaseIterable, Codable, Sendable, Identifiable {
    case all, unread, reading, finished, pdf, epub, notes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .unread: return "Unread"
        case .reading: return "Reading"
        case .finished: return "Finished"
        case .pdf: return "PDF"
        case .epub: return "EPUB"
        case .notes: return "Notes"
        }
    }

    public func matches(_ d: NPDocument) -> Bool {
        switch self {
        case .all: return true
        case .unread: return !d.isFinished && (d.readingProgress ?? 0) <= 0
        case .reading: return !d.isFinished && (d.readingProgress ?? 0) > 0
        case .finished: return d.isFinished
        case .pdf: return d.type == .pdf || d.type == .arxiv
        case .epub: return d.type == .epub
        case .notes: return [.md, .txt, .docx].contains(d.type)
        }
    }
}

public enum LibrarySort: String, CaseIterable, Codable, Sendable, Identifiable {
    case lastRead, added, title, author

    public var id: String { rawValue }

    /// "Sorted by …"
    public var title: String {
        switch self {
        case .lastRead: return "Last read"
        case .added: return "Date added"
        case .title: return "Title"
        case .author: return "Author"
        }
    }
}

public extension NPDocument {
    /// The last word was reached (and it isn't being read again).
    var isFinished: Bool { (readingProgress ?? 0) >= 0.999 }

    /// "Ada Lovelace", "A. Rossi and B. Verdi", "A. Rossi and others"
    var byline: String {
        switch authors.count {
        case 0: return subtitle ?? ""
        case 1: return authors[0]
        case 2: return "\(authors[0]) and \(authors[1])"
        default: return "\(authors[0]) and others"
        }
    }

    /// What a cover and a saved text of it are kept under.
    var version: String { ingestFinishedAt.map(ReadingStamp.string) ?? "unprepared" }

    /// Words from the place to the end; nil when it can't be told.
    var wordsLeft: Int? {
        guard let words = wordCount, words > 0 else { return nil }
        return Int(Double(words) * (1 - min(1, max(0, readingProgress ?? 0))))
    }
}

public enum LibraryRules {
    /// Every word of the query is in the title, the subtitle or an author
    /// (accents and case don't matter).
    public static func matches(_ d: NPDocument, query: String) -> Bool {
        let words = ReadingText.searchQuery(query)
        guard !words.isEmpty else { return true }
        let text = ReadingText.fold(([d.title, d.subtitle ?? ""] + d.authors).joined(separator: " "))
        return words.allSatisfy(text.contains)
    }

    public static func arrange(_ documents: [NPDocument], filter: LibraryFilter = .all, sort: LibrarySort = .lastRead, query: String = "") -> [NPDocument] {
        let shown = documents.filter { filter.matches($0) && matches($0, query: query) }
        func added(_ d: NPDocument) -> Date { d.createdAt ?? .distantPast }
        /// "The Quantum Vacuum" stands under Q.
        func key(_ s: String) -> String {
            let folded = ReadingText.fold(s).trimmingCharacters(in: .whitespacesAndNewlines)
            for article in ["the ", "a ", "an "] where folded.hasPrefix(article) { return String(folded.dropFirst(article.count)) }
            return folded
        }
        switch sort {
        case .lastRead:
            // Something new is as recent as something just read.
            return shown.sorted { (max($0.lastReadAt ?? .distantPast, added($0)), $0.id) > (max($1.lastReadAt ?? .distantPast, added($1)), $1.id) }
        case .added:
            return shown.sorted { (added($0), $0.id) > (added($1), $1.id) }
        case .title:
            let keys = Dictionary(shown.map { ($0.id, key($0.title)) }) { a, _ in a }
            return shown.sorted { ordered(keys[$0.id]!, keys[$1.id]!, $0.id, $1.id) }
        case .author:
            // By the last name; those without an author at the end.
            let keys = Dictionary(shown.map { d in
                (d.id, d.authors.first.map { key(String($0.split(separator: " ").last ?? "")) + " " + key(d.title) } ?? "\u{10ffff}" + key(d.title))
            }) { a, _ in a }
            return shown.sorted { ordered(keys[$0.id]!, keys[$1.id]!, $0.id, $1.id) }
        }
    }

    private static func ordered(_ a: String, _ b: String, _ idA: String, _ idB: String) -> Bool {
        let c = a.compare(b, options: [.numeric])
        return c == .orderedSame ? idA < idB : c == .orderedAscending
    }

    /// The document to go on with: the last one read that isn't finished.
    public static func continueReading(_ documents: [NPDocument]) -> NPDocument? {
        documents.filter { LibraryFilter.reading.matches($0) && $0.lastReadAt != nil && $0.status != .failed }
            .max { ($0.lastReadAt!, $0.id) < ($1.lastReadAt!, $1.id) }
    }
}
