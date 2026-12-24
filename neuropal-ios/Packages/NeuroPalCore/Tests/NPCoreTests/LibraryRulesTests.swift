import Foundation
import Testing
@testable import NPCore

private func doc(_ id: String, _ title: String, _ type: DocumentType = .pdf, read: Double = 0, last: Double? = nil, added: Double = 0,
                 authors: [String] = [], status: DocumentStatus = .ready) -> NPDocument {
    NPDocument(id: id, title: title, type: type, status: status, wordCount: 1000, readingProgress: read,
               lastReadAt: last.map { Date(timeIntervalSince1970: $0) }, createdAt: Date(timeIntervalSince1970: added), authors: authors)
}

private let shelf = [
    doc("a", "The Quantum Vacuum", read: 0.4, last: 500, added: 10, authors: ["Peter W. Milonni"]),
    doc("b", "Éléments de théorie", .epub, read: 1, last: 900, added: 20, authors: ["Claude Müller", "B. Zanetti"]),
    doc("c", "Lab notes 10", .md, added: 950),
    doc("d", "Lab notes 9", .txt, added: 30),
    doc("e", "Broken scan", .djvu, read: 0.1, last: 990, added: 5, status: .failed),
]

@Test func theLibraryInEveryOrder() {
    func ids(_ s: LibrarySort) -> [String] { LibraryRules.arrange(shelf, sort: s).map(\.id) }
    #expect(ids(.lastRead) == ["e", "c", "b", "a", "d"])
    #expect(ids(.added) == ["c", "d", "b", "a", "e"])
    #expect(ids(.title) == ["e", "b", "d", "c", "a"])
    #expect(ids(.author) == ["a", "b", "e", "d", "c"])
}

@Test func theLibraryFilteredAndSearched() {
    func ids(_ f: LibraryFilter, _ q: String = "") -> [String] { LibraryRules.arrange(shelf, filter: f, sort: .added, query: q).map(\.id).sorted() }
    #expect(ids(.unread) == ["c", "d"])
    #expect(ids(.reading) == ["a", "e"])
    #expect(ids(.finished) == ["b"])
    #expect(ids(.epub) == ["b"] && ids(.notes) == ["c", "d"])
    #expect(ids(.all, "theorie ELEMENTS") == ["b"])
    #expect(ids(.all, "muller") == ["b"] && ids(.all, "notes") == ["c", "d"] && ids(.all, "nothing") == [])
    #expect(LibraryRules.continueReading(shelf)?.id == "a")
    #expect(LibraryRules.continueReading([]) == nil)
    #expect(shelf[0].wordsLeft == 600 && shelf[1].byline == "Claude Müller and B. Zanetti")
}
