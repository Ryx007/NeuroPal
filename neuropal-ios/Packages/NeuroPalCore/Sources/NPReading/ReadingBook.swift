// An open document's structure, the same for a text and an EPUB: what the
// slider, the bars, the contents and the page need to know of it.
import Foundation

public struct ReadingBook: Sendable {
    /// One line of the contents.
    public struct Entry: Sendable, Equatable, Identifiable {
        public let id: Int
        public let title: String
        public let depth: Int
        public let position: Int
    }

    /// A line of an EPUB's contents as the server sends it.
    public struct Node: Sendable {
        public let title: String
        /// Nil when it leads nowhere in the book.
        public let position: Int?
        public let children: [Node]
        public init(title: String, position: Int?, children: [Node] = []) {
            self.title = title
            self.position = position
            self.children = children
        }
    }

    public let isEpub: Bool
    public let timeline: ReadingTimeline
    public let pages: ReadingPages
    public let contents: [Entry]
    /// How many chapters the page has: an EPUB's files, a text's parts.
    public let chapterCount: Int
    /// The document's own language, or the one it is written in; nil when it can't be told.
    public let language: String?
    /// A text document's words and parts.
    public let text: TextDocument?

    public init(_ text: TextDocument, language: String? = nil) {
        self.text = text
        isEpub = false
        timeline = ReadingTimeline(isEpub: false, chapterWords: text.chapterLengths)
        pages = ReadingPages(timeline, anchors: text.anchors.map { (String($0.page), $0.position) }, pageCount: text.pageCount)
        contents = text.chapters.enumerated().map { Entry(id: $0.offset, title: $0.element.title, depth: 0, position: $0.element.start) }
        chapterCount = text.parts.count
        self.language = language ?? ReadingLanguage.detect(text.words)
    }

    /// - Parameter chapters: the words of each file of the book.
    /// - Parameter pageList: the printed pages, as positions.
    public init(chapters: [Int], contents nodes: [Node], pageList: [(label: String, position: Int)], language: String?) {
        text = nil
        isEpub = true
        timeline = ReadingTimeline(isEpub: true, chapterWords: chapters)
        pages = ReadingPages(timeline, anchors: pageList)
        var list: [Entry] = []
        func add(_ nodes: [Node], _ depth: Int) {
            for n in nodes {
                let title = U.squeezed(n.title.utf16).string
                // A line that leads nowhere goes where its first child does.
                if !title.isEmpty, let at = n.position ?? n.children.lazy.compactMap(\.position).first {
                    list.append(Entry(id: list.count, title: title, depth: min(depth, 4), position: at))
                }
                add(n.children, depth + 1)
            }
        }
        add(nodes, 0)
        contents = list
        chapterCount = chapters.count
        self.language = language
    }

    /// Where a position is for the page.
    public func screen(_ position: Int) -> (chapter: Int, word: Int) {
        guard let text else {
            let (c, w) = ReadingPosition.unpack(position)
            return c < chapterCount ? (c, w) : (max(0, chapterCount - 1), 0)
        }
        let p = min(max(0, position), max(0, text.words.count - 1))
        let part = text.part(at: p)
        return (part, p - text.parts[part].start)
    }

    public func position(chapter: Int, word: Int) -> Int {
        guard let text else { return ReadingPosition.pack(chapter: chapter, word: word) }
        return text.parts[min(max(0, chapter), text.parts.count - 1)].start + max(0, word)
    }

    /// The line of the contents a position falls under: the latest start at or
    /// before it, chapters before their sections.
    public func entry(at position: Int) -> Entry? {
        func latest(_ depth: Int) -> Entry? {
            var hit: Entry?
            for e in contents where e.position <= position && e.depth <= depth && e.position >= hit?.position ?? 0 { hit = e }
            return hit
        }
        return latest(1) ?? latest(.max)
    }

    public func chapterTitle(at position: Int) -> String? { entry(at: position)?.title }

    /// "Page 12 of 210, chapter 2: Correlation functions", for a screen reader.
    public func spokenPlace(_ position: Int) -> String {
        let page = pages.text(at: position)
        guard let title = chapterTitle(at: position) else { return page }
        return "\(page), \(title)"
    }

    /// The last word there is.
    public var end: Int { timeline.position(atOffset: max(0, timeline.total - 1)) }
}
