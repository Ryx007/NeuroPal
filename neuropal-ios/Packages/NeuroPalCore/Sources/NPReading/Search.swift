// Search in a document: accents, ligatures, curly quotes and punctuation
// don't matter. Ported from packages/reader (foldText, searchWords, …).
import Foundation

public enum ReadingText {
    /// Accented letter → plain letters.
    private static let table: [UInt32: String] = {
        var t: [UInt32: String] = [:]
        // By scalar: Swift compares characters by meaning, the table by code.
        for (base, letters) in foldGroups { for s in letters.unicodeScalars { t[s.value] = base } }
        return t
    }()

    /// Lower case, accents and ligatures undone, combining marks and soft
    /// hyphens dropped, curly quotes and dashes made plain.
    public static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            let c = u.value
            if c < 0x80 {
                out.append((0x41...0x5a).contains(c) ? Unicode.Scalar(UInt8(c + 32)) : u)
                continue
            }
            if let mapped = table[c] {
                out.append(contentsOf: mapped.unicodeScalars)
                continue
            }
            switch c {
            case 0x0300...0x036f, 0x00ad, 0x200b...0x200d, 0xfeff: continue
            case 0x2018, 0x2019, 0x02bc: out.append("'")
            case 0x201c, 0x201d: out.append("\"")
            case 0x2010...0x2015: out.append("-")
            case 0x391...0x3a9, 0x410...0x42f: out.append(Unicode.Scalar(c + 32)!)
            default: out.append(u)
            }
        }
        return String(out)
    }

    private static let punctuation: [ClosedRange<UInt32>] = [
        0x21...0x2f, 0x3a...0x40, 0x5b...0x60, 0x7b...0x7e, 0xa1...0xa1, 0xa7...0xa7, 0xab...0xab, 0xb6...0xb7,
        0xbb...0xbb, 0xbf...0xbf, 0x2010...0x2027, 0x2030...0x205e, 0x3001...0x3003, 0x3008...0x3011, 0x3014...0x301f,
        0xff01...0xff0f, 0xff1a...0xff20, 0xff3b...0xff40, 0xff5b...0xff65,
    ]

    static func isPunctuation(_ u: Unicode.Scalar) -> Bool {
        for r in punctuation {
            if u.value < r.lowerBound { return false }
            if u.value <= r.upperBound { return true }
        }
        return false
    }

    /// A word as search compares it: folded, without punctuation at its ends.
    public static func searchWord(_ word: String) -> String {
        var f = Substring(fold(word)).unicodeScalars
        while let a = f.first, isPunctuation(a) { f.removeFirst() }
        while let b = f.last, isPunctuation(b) { f.removeLast() }
        return String(f)
    }

    public static func searchIndex(_ words: [String]) -> [String] { words.map(searchWord) }

    /// Splits like JavaScript's `\s+`, which the word streams are made with.
    static func split(_ s: String) -> [String] {
        s.unicodeScalars.split { u in
            switch u.value {
            case 0x09...0x0d, 0x20, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff: return true
            default: return false
            }
        }.map(String.init)
    }

    /// What the person typed → comparable words.
    public static func searchQuery(_ query: String) -> [String] {
        split(prefix16(query, 200)).map(searchWord).filter { !$0.isEmpty }
    }

    /// The first `max` UTF-16 units (how the other apps count), never half a
    /// character.
    static func prefix16(_ s: String, _ max: Int) -> String {
        guard s.utf16.count > max else { return s }
        var units = Array(s.utf16.prefix(max))
        if let l = units.last, UTF16.isLeadSurrogate(l) { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }

    public struct Hit: Sendable, Equatable, Hashable {
        /// Word indexes, both included.
        public let start: Int
        public let end: Int
    }

    /// Where a query (`searchQuery`) occurs in a word stream (`searchIndex`).
    public static func search(_ index: [String], for query: [String], limit: Int = 200) -> [Hit] {
        var hits: [Hit] = []
        guard let first = query.first else { return hits }
        // Compared as UTF-8: the folded words are plain letters, and it is
        // many times faster than comparing characters.
        let q = query.map { Array($0.utf8) }
        let last = q.count - 1
        var i = -1
        while i + 1 < index.count, hits.count < limit {
            i += 1
            let w = index[i]
            if w.isEmpty { continue }
            if last == 0 {
                if contains(w.utf8, first.utf8) { hits.append(Hit(start: i, end: i)) }
                continue
            }
            guard ends(w.utf8, with: q[0]) else { continue }
            var j = i
            var k = 1
            while k <= last {
                repeat { j += 1 } while j < index.count && index[j].isEmpty
                guard j < index.count,
                      k == last ? index[j].utf8.starts(with: q[k]) : index[j].utf8.elementsEqual(q[k]) else { break }
                k += 1
            }
            if k > last {
                hits.append(Hit(start: i, end: j))
                i = j
            }
        }
        return hits
    }

    private static func ends(_ w: String.UTF8View, with q: [UInt8]) -> Bool {
        w.count >= q.count && w.suffix(q.count).elementsEqual(q)
    }

    private static func contains(_ w: String.UTF8View, _ q: String.UTF8View) -> Bool {
        let n = q.count
        guard n > 0, w.count >= n, let head = q.first else { return false }
        var at = w.startIndex
        var left = w.count
        while left >= n {
            if w[at] == head, w[at...].starts(with: q) { return true }
            at = w.index(after: at)
            left -= 1
        }
        return false
    }

    public struct Snippet: Sendable, Equatable {
        public let before: String
        public let match: String
        public let after: String
    }

    /// The words around a hit.
    public static func snippet(_ words: [String], start: Int, end: Int, radius: Int = 8) -> Snippet {
        let s = min(max(start, 0), max(0, words.count - 1))
        let e = min(max(end, s), max(0, words.count - 1))
        let from = max(0, s - radius)
        let to = min(words.count, e + 1 + radius)
        func join(_ a: Int, _ b: Int) -> String { a < min(b, words.count) ? words[a..<min(b, words.count)].joined(separator: " ") : "" }
        return Snippet(before: (from > 0 ? "… " : "") + join(from, s), match: join(s, e + 1),
                       after: join(e + 1, to) + (to < words.count ? " …" : ""))
    }

    /// Where a highlight is now. Word numbers can shift when a document is
    /// processed again: its words are checked and, if they moved, looked for;
    /// the nearest place that matches wins. Nil = its words are gone.
    public static func reanchor(_ words: [String], start: Int, end: Int, excerpt: String) -> (start: Int, end: Int, moved: Bool)? {
        let want = Array(split(excerpt).map(searchWord).filter { !$0.isEmpty }.prefix(12))
        let inside = start >= 0 && start < words.count
        guard !want.isEmpty else { return inside ? (start, min(end, words.count - 1), false) : nil }
        func matches(_ i: Int) -> Bool {
            var k = 0
            var j = i
            while j < words.count, k < want.count {
                let w = searchWord(words[j])
                j += 1
                if w.isEmpty { continue }
                if w != want[k] { return false }
                k += 1
            }
            return k == want.count
        }
        func startsWord(_ i: Int) -> Bool { words.indices.contains(i) && searchWord(words[i]) == want[0] }
        if inside, matches(start) { return (start, min(end, words.count - 1), false) }
        // From the nearest word there is (the document may have become shorter).
        let from = min(max(start, 0), words.count - 1)
        var d = 0
        while from - d >= 0 || from + d < words.count {
            for i in [from - d, from + d] where startsWord(i) && matches(i) {
                return (i, min(i + (end - start), words.count - 1), true)
            }
            d += 1
        }
        return nil
    }
}
