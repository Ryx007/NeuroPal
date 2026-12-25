// A text document (PDF, arXiv, Word, Markdown, plain text) as the reader sees
// it: one stream of words that the page, the highlight, the voice, the saved
// place, bookmarks and Ask's citations all share. Ported from
// packages/reader/src/text.js, which explains each rule, and checked against
// Tests/NPReadingTests/Fixtures/text-cases.json.
//
// Works on UTF-16 code units, as JavaScript does: 250 000 words take a small
// part of a second.
import Foundation

public struct TextDocument: Sendable {
    /// An entry of the server's contents.
    public struct Heading: Sendable, Equatable {
        public let title: String
        public let startParagraph: Int?
        public let startPage: Int?
        public init(title: String, startParagraph: Int? = nil, startPage: Int? = nil) {
            self.title = title
            self.startParagraph = startParagraph
            self.startPage = startPage
        }
    }

    /// Where a printed page starts, in paragraphs.
    public struct PageStart: Sendable, Equatable {
        public let page: Int
        public let startParagraph: Int
        public init(page: Int, startParagraph: Int) {
            self.page = page
            self.startParagraph = startParagraph
        }
    }

    public struct Limits: Sendable {
        /// One chapter frame of the reading page holds at most about this many words.
        public var maxWords = 12_000
        /// A chapter starts on a new page unless the one before is shorter than this.
        public var minWords = 1500
        /// A wall of text is broken at the next end of a sentence after this many words.
        public var longParagraph = 160
        public init() {}
    }

    public struct Equation: Sendable, Equatable {
        public let word: Int
        /// Nil for the broken symbols a PDF makes of one.
        public let tex: String?
    }

    public struct Paragraph: Sendable {
        public enum Kind: String, Sendable { case text, heading, math }
        public let start: Int
        public let end: Int
        /// Its number in the server's paragraphs (contents and page anchors count those).
        public let canonical: Int
        public let kind: Kind
        public let text: String
    }

    public struct Chapter: Sendable, Equatable {
        public let title: String
        public let start: Int
        public let end: Int
    }

    /// What the reading page lays out at a time (it calls it a chapter).
    public struct Part: Sendable, Equatable {
        public let start: Int
        public let end: Int
        /// Its paragraphs.
        public let first: Int
        public let last: Int
    }

    // Every end is one past the last.
    public let words: [String]
    public let equations: [Equation]
    public let paragraphs: [Paragraph]
    public let flow: ReadingFlow
    /// Empty when the document has none.
    public let chapters: [Chapter]
    public let parts: [Part]
    /// The printed pages, in words.
    public let anchors: [(page: Int, position: Int)]
    public let pageCount: Int

    public init(text: String, contents: [Heading] = [], pageMap: [PageStart] = [], pageCount: Int = 0, limits: Limits = Limits()) {
        let canonical = Self.split(text)
        let map = pageMap.enumerated()
            .sorted { ($0.element.startParagraph, $0.element.page, $0.offset) < ($1.element.startParagraph, $1.element.page, $1.offset) }.map(\.element)
        self.pageCount = max(0, pageCount)

        var found: [(title: String, at: Int)]?
        if !canonical.isEmpty, contents.count >= 2 {
            found = Self.chapters(from: contents, count: canonical.count,
                                  pageMap: map.enumerated().sorted { ($0.element.page, $0.offset) < ($1.element.page, $1.offset) }.map(\.element),
                                  pageCount: self.pageCount)
        }
        if found == nil { found = Self.chapters(fromHeadings: canonical) }
        let titleAt = Dictionary((found ?? []).map { ($0.at, $0.title) }) { a, _ in a }

        var words: [String] = []
        var equations: [Equation] = []
        var paragraphs: [Paragraph] = []
        var paragraphOf: [Int32] = []
        var startOf: [Int] = [] // canonical paragraph → its first word
        words.reserveCapacity(text.utf8.count / 6)
        paragraphOf.reserveCapacity(text.utf8.count / 6)
        for (c, p) in canonical.enumerated() {
            let start = words.count
            startOf.append(start)
            let tex = ReadingMath.paragraph(p)
            if tex != nil || ReadingMath.isSymbols(p) {
                words.append(tex.map(ReadingMath.text) ?? p.string)
                equations.append(Equation(word: start, tex: tex))
                paragraphOf.append(Int32(paragraphs.count))
                paragraphs.append(Paragraph(start: start, end: start + 1, canonical: c, kind: .math, text: p.string))
                continue
            }
            let tokens = Self.tokens(p)
            let kind: Paragraph.Kind = titleAt[c].map { Self.isTitleLine(p.string, $0) } == true ? .heading : .text
            var from = 0 // first token of the piece being made
            for (i, t) in tokens.enumerated() {
                if let tex = t.tex {
                    equations.append(Equation(word: words.count, tex: tex))
                    words.append(ReadingMath.text(tex))
                } else {
                    words.append(p[t.start..<t.end].string)
                }
                paragraphOf.append(Int32(paragraphs.count))
                var cut = i == tokens.count - 1
                if !cut, t.tex == nil, i + 1 - from >= limits.longParagraph, (tokens.count - i - 1) * 2 >= limits.longParagraph {
                    let next = tokens[i + 1]
                    cut = next.start > t.end && ReadingSentence.ends(words[words.count - 1], next: next.tex == nil ? p[next.start..<next.end].string : nil)
                }
                if cut {
                    paragraphs.append(Paragraph(start: start + from, end: start + i + 1, canonical: c, kind: kind, text: p[tokens[from].start..<t.end].string))
                    from = i + 1
                }
            }
        }
        let total = words.count

        var chapters: [Chapter] = []
        if let found {
            var starts = found.map { (title: $0.title, start: startOf[$0.at]) }
            if let first = starts.first, first.start > 0 { starts.insert((title: "Beginning", start: 0), at: 0) }
            for (i, c) in starts.enumerated() {
                chapters.append(Chapter(title: c.title, start: c.start, end: i + 1 < starts.count ? starts[i + 1].start : total))
            }
        }

        let atoms = Set(equations.map(\.word))
        flow = ReadingFlow(words: words, paragraphs: paragraphOf) { atoms.contains($0) }
        parts = Self.parts(paragraphs, chapters, total: total, limits: limits)
        anchors = map.filter { $0.startParagraph >= 0 && $0.startParagraph < canonical.count }.map { ($0.page, startOf[$0.startParagraph]) }
        self.words = words
        self.equations = equations
        self.paragraphs = paragraphs
        self.chapters = chapters
    }

    // MARK: Paragraphs and words

    /// The text between blank lines, white space made single spaces.
    static func split(_ text: String) -> [Units] {
        let u = Units(text)
        var out: [Units] = []
        func add(_ from: Int, _ to: Int) {
            guard from < to else { return }
            let p = U.squeezed(u[from..<to])
            if !p.isEmpty { out.append(p) }
        }
        var from = 0
        var i = 0
        while i < u.count {
            guard u[i] == U.newline, i + 1 < u.count, u[i + 1] == U.newline else {
                i += 1
                continue
            }
            add(from, i)
            while i < u.count, u[i] == U.newline { i += 1 }
            from = i
        }
        add(from, u.count)
        return out
    }

    struct Token: Equatable {
        let start: Int
        let end: Int
        let tex: String?
    }

    /// What stands between spaces; a whole equation is one word.
    static func tokens(_ p: Units) -> [Token] {
        var out: [Token] = []
        func plain(_ from: Int, _ to: Int) {
            var s = from
            while s < to {
                while s < to, p[s] == U.space { s += 1 }
                var e = s
                while e < to, p[e] != U.space { e += 1 }
                if e > s { out.append(Token(start: s, end: e, tex: nil)) }
                s = e
            }
        }
        var at = 0
        while let m = ReadingMath.next(in: p, from: at) {
            plain(at, m.start)
            out.append(Token(start: m.start, end: m.end, tex: m.tex))
            at = m.end
        }
        plain(at, p.count)
        return out
    }

    // MARK: Chapters

    /// `^(?:chapter|part|…)(?![a-z])`, in any case.
    private static let headingWords = ["chapter", "part", "appendix", "preface", "introduction", "bibliography", "references", "conclusions", "conclusion",
                                       "abstract", "epilogue", "prologue", "capitolo", "parte", "appendice", "prefazione", "introduzione", "bibliografia",
                                       "conclusioni"].map { Units($0) }

    /// Does this line look like a heading? (documents that came without contents)
    public static func looksLikeHeading(_ line: String) -> Bool { looksLikeHeading(Units(line)) }

    static func looksLikeHeading(_ p: Units) -> Bool {
        guard p.count <= 70, let first = p.first, let last = p.last, ![0x2e, 0x21, 0x3f, 0x2c, 0x3b].contains(last) else { return false }
        for w in headingWords where p.count >= w.count {
            let same = zip(p, w).allSatisfy { U.isLetter($0) && $0 | 32 == $1 }
            if same, p.count == w.count || !U.isLetter(p[w.count]) { return true }
        }
        // "3. The setup"
        var i = 0
        while i < p.count, i < 2, U.isDigit(p[i]) { i += 1 }
        if i > 0 {
            if i < p.count, p[i] == 0x2e { i += 1 }
            let spaces = i
            while i < p.count, p[i] == U.space { i += 1 }
            if i > spaces, i < p.count, (65...90).contains(p[i]) { return true }
        }
        guard (65...90).contains(first) else { return false }
        var run = 0
        var three = false
        for c in p {
            run = (65...90).contains(c) ? run + 1 : 0
            if run == 3 { three = true }
        }
        let s = p.string
        return three && s == s.uppercased()
    }

    private static func squash(_ s: String) -> [UInt8] { s.lowercased().utf8.filter { (97...122).contains($0) || (48...57).contains($0) } }

    /// Is this paragraph the chapter's own heading line?
    static func isTitleLine(_ p: String, _ title: String) -> Bool {
        let a = squash(p)
        let b = squash(title)
        return b.count >= 3 && (a == b || (a.starts(with: b) && a.count <= b.count + 24))
    }

    /// Where each chapter starts, from the server's contents.
    private static func chapters(from contents: [Heading], count: Int, pageMap: [PageStart], pageCount: Int) -> [(title: String, at: Int)]? {
        let known = contents.enumerated().map { (i, entry) -> (title: String, at: Int?, guess: Int?) in
            var at = entry.startParagraph.flatMap { $0 >= 0 ? $0 : nil }
            let page = entry.startPage == 0 ? nil : entry.startPage
            if at == nil, let page {
                for e in pageMap {
                    if e.page > page { break }
                    at = e.startParagraph
                }
            }
            let title = U.squeezed(entry.title.utf16).string
            // No text anchor and no page map: in proportion, between its neighbours.
            var guess: Int?
            if at == nil, let page, pageCount > 0 {
                guess = min(count - 1, Int((Double(page - 1) / Double(pageCount) * Double(count) + 0.5).rounded(.down)))
            }
            return (title.isEmpty ? "Chapter \(i + 1)" : title, at.map { min($0, count - 1) }, guess)
        }
        var out: [(title: String, at: Int)] = []
        for (i, k) in known.enumerated() {
            var at = k.at ?? 0
            if k.at == nil {
                guard let guess = k.guess else { continue }
                let lo = known[..<i].last { $0.at != nil }?.at ?? -1
                let hi = known[(i + 1)...].first { $0.at != nil }?.at ?? count
                at = max(lo + 1, min(guess, hi - 1))
            }
            if at >= count { continue }
            if let last = out.last, at <= last.at { continue }
            out.append((k.title, at))
        }
        return out.count >= 2 ? out : nil
    }

    /// … or from lines that look like headings, when they make a believable book.
    private static func chapters(fromHeadings paragraphs: [Units]) -> [(title: String, at: Int)]? {
        let found = paragraphs.indices.filter { looksLikeHeading(paragraphs[$0]) }
        // Slivers (a contents page, running heads) belong to the chapter before.
        let out = found.indices.filter { k in (k + 1 < found.count ? found[k + 1] : paragraphs.count) - found[k] - 1 >= 5 }.map { found[$0] }
        guard out.count >= 3, Double(out.count) <= max(6, Double(paragraphs.count) / 15) else { return nil }
        return out.map { (paragraphs[$0].string, $0) }
    }

    // MARK: Parts

    /// The pieces the reading page lays out one at a time. Each starts on a
    /// new page, so there are as few as possible: a paper is one piece; a
    /// book has one per chapter; a very long chapter is cut into even pieces
    /// between paragraphs.
    private static func parts(_ paragraphs: [Paragraph], _ chapters: [Chapter], total: Int, limits: Limits) -> [Part] {
        guard !paragraphs.isEmpty else { return [Part(start: 0, end: 0, first: 0, last: 0)] }
        var starts = [0]
        if total > limits.maxWords {
            for c in chapters where c.start - starts[starts.count - 1] >= limits.minWords && total - c.start >= limits.minWords { starts.append(c.start) }
        }
        var cuts: [Int] = []
        for (i, s) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1] : total
            let pieces = (end - s + limits.maxWords - 1) / limits.maxWords
            cuts.append(s)
            for k in 1..<max(1, pieces) {
                let goal = s + (end - s) * k / pieces
                var lo = 0
                var hi = paragraphs.count - 1
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if paragraphs[mid].start >= goal { hi = mid } else { lo = mid + 1 }
                }
                let at = paragraphs[lo].start
                if at >= goal, at > cuts[cuts.count - 1], at < end { cuts.append(at) }
            }
        }
        var out: [Part] = []
        var p = 0
        for (i, start) in cuts.enumerated() {
            let end = i + 1 < cuts.count ? cuts[i + 1] : total
            let first = p
            while p < paragraphs.count, paragraphs[p].start < end { p += 1 }
            out.append(Part(start: start, end: end, first: first, last: p))
        }
        return out
    }

    private static func range(_ count: Int, _ start: (Int) -> Int, _ word: Int) -> Int? {
        guard count > 0 else { return nil }
        var lo = 0
        var hi = count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if start(mid) <= word { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// The part a word is in.
    public func part(at word: Int) -> Int { Self.range(parts.count, { parts[$0].start }, word) ?? 0 }
    /// The chapter a word is in; nil when the document has none.
    public func chapter(at word: Int) -> Int? { Self.range(chapters.count, { chapters[$0].start }, word) }

    /// One chapter for the whole text when it has none.
    public var chapterLengths: [Int] { chapters.isEmpty ? [words.count] : chapters.map { $0.end - $0.start } }

    // MARK: For the page

    /// One part as the reading page wants it (page/chapter.js, kind "text").
    public func blocks(part: Int) -> [PageBlock] {
        let p = parts[part]
        return paragraphs[p.first..<p.last].map { p in
            let text = Units(p.text)
            if p.kind == .math {
                let tex = ReadingMath.paragraph(text)
                return .math(tex: tex, show: tex.map(ReadingMath.text) ?? p.text)
            }
            var pieces: [PageBlock.Piece] = []
            var at = 0
            while let m = ReadingMath.next(in: text, from: at) {
                if m.start > at { pieces.append(.text(text[at..<m.start].string)) }
                pieces.append(.equation(tex: m.tex, show: ReadingMath.text(m.tex), display: m.display))
                at = m.end
            }
            if pieces.isEmpty { return .text(p.text, heading: p.kind == .heading) }
            if at < text.count { pieces.append(.text(text[at...].string)) }
            return .pieces(pieces, heading: p.kind == .heading)
        }
    }
}

/// A paragraph of a text document, as the page's "chapter" command takes it.
public enum PageBlock: Encodable, Sendable {
    public enum Piece: Encodable, Sendable {
        case text(String)
        case equation(tex: String, show: String, display: Bool)

        private enum Key: String, CodingKey { case tex, show, display }

        public func encode(to encoder: any Encoder) throws {
            switch self {
            case .text(let s):
                var c = encoder.singleValueContainer()
                try c.encode(s)
            case .equation(let tex, let show, let display):
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(tex, forKey: .tex)
                try c.encode(show, forKey: .show)
                if display { try c.encode(true, forKey: .display) }
            }
        }
    }

    case text(String, heading: Bool)
    case pieces([Piece], heading: Bool)
    case math(tex: String?, show: String)

    private enum Key: String, CodingKey { case kind, text, parts, tex, show }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .text(let s, let heading):
            try c.encode(heading ? "heading" : "text", forKey: .kind)
            try c.encode(s, forKey: .text)
        case .pieces(let list, let heading):
            try c.encode(heading ? "heading" : "text", forKey: .kind)
            try c.encode(list, forKey: .parts)
        case .math(let tex, let show):
            try c.encode("math", forKey: .kind)
            try c.encode(tex, forKey: .tex)
            try c.encode(show, forKey: .show)
        }
    }
}
