// Bookmarks, highlights and notes: cleaning, joining, merging between
// devices. Ported from packages/reader/src/index.js.
import Foundation

/// The four highlight colours. The name is stored; the fill depends on the
/// page, and the underline style tells the four apart without seeing colour.
public enum HighlightColour: String, CaseIterable, Codable, Sendable, Identifiable {
    case yellow, green, blue, pink

    public enum Underline: String, Sendable { case solid, dotted, dashed, double }

    public var id: String { rawValue }
    public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// Fill on a light page, fill on a dark page.
    public var light: String { spec.0 }
    public var dark: String { spec.1 }
    public var underline: Underline { spec.2 }
    /// The underline's (and a list marker's) colour on a light and a dark page.
    public var ink: String { spec.3 }
    public var inkDark: String { spec.4 }

    private var spec: (String, String, Underline, String, String) {
        switch self {
        case .yellow: return ("#FFE58F", "#5C4B0E", .solid, "#8A6A00", "#FFD84D")
        case .green: return ("#BFE9BE", "#1E4F2D", .dotted, "#1F6B33", "#7DDC92")
        case .blue: return ("#C2DEFF", "#1D4270", .dashed, "#1B5EA8", "#8CC2FF")
        case .pink: return ("#FFCBDD", "#5E2743", .double, "#A3285F", "#FF9CC4")
        }
    }

    /// A stored colour → one of the four. Older apps stored a hex value: the
    /// nearest hue wins.
    public init(stored value: String?) {
        let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let known = HighlightColour(rawValue: v) { self = known; return }
        let hex = v.hasPrefix("#") ? String(v.dropFirst()) : v
        guard hex.utf8.count == 6, hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let n = Int(hex, radix: 16) else { self = .yellow; return }
        let r = Double(n >> 16) / 255
        let g = Double((n >> 8) & 255) / 255
        let b = Double(n & 255) / 255
        let top = max(r, g, b)
        let d = top - min(r, g, b)
        if d < 0.04 { self = .yellow; return }
        var h: Double
        if top == r { h = ((g - b) / d + 6).truncatingRemainder(dividingBy: 6) } else if top == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h *= 60
        if h < 20 || h >= 290 { self = .pink } else if h < 75 { self = .yellow } else if h < 170 { self = .green } else { self = .blue }
    }
}

/// One bookmark or highlight, as every client and the server keep it.
/// `wordStart` and `wordEnd` are positions, both included. A deleted one
/// keeps only its id, kind and stamps.
public struct ReadingAnnotation: Sendable, Equatable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable { case highlight, bookmark }

    public static let maxNote = 4000
    public static let maxExcerpt = 600

    public let id: String
    public let kind: Kind
    public let wordStart: Int
    public let wordEnd: Int
    public let color: HighlightColour?
    public let excerpt: String
    public let note: String
    public let page: String?
    public let createdAt: String
    public let updatedAt: String
    public let deletedAt: String?

    public var isDeleted: Bool { deletedAt != nil }

    var stamp: String {
        if let deletedAt, deletedAt > updatedAt { return deletedAt }
        return updatedAt
    }

    /// The parts of an annotation as they arrive from outside.
    public init?(id: String, kind: String?, wordStart: Double?, wordEnd: Double? = nil, color: String? = nil,
                 excerpt: String? = nil, note: String? = nil, page: String? = nil,
                 createdAt: String? = nil, updatedAt: String? = nil, deletedAt: String? = nil) {
        guard (1...64).contains(id.utf8.count),
              id.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45 }),
              let kind = kind.flatMap(Kind.init(rawValue:)) else { return nil }
        let created = ReadingStamp.isValid(createdAt) ? createdAt : nil
        guard let updated = ReadingStamp.isValid(updatedAt) ? updatedAt : created else { return nil }
        self.id = id
        self.kind = kind
        self.createdAt = created ?? updated
        self.updatedAt = updated
        if ReadingStamp.isValid(deletedAt) {
            self.deletedAt = deletedAt
            self.wordStart = 0
            self.wordEnd = 0
            self.color = nil
            self.excerpt = ""
            self.note = ""
            self.page = nil
            return
        }
        func whole(_ v: Double?) -> Int? {
            guard let v, v.isFinite, v == v.rounded(.down), v >= 0, v <= 9_007_199_254_740_991 else { return nil }
            return Int(v)
        }
        guard let start = whole(wordStart) else { return nil }
        self.deletedAt = nil
        self.wordStart = start
        self.wordEnd = kind == .bookmark ? start : max(start, whole(wordEnd) ?? start)
        self.color = kind == .highlight ? HighlightColour(stored: color) : nil
        self.excerpt = Self.clean(excerpt, Self.maxExcerpt)
        self.note = kind == .highlight ? Self.clean(note, Self.maxNote) : ""
        let p = Self.clean(page, 20)
        self.page = p.isEmpty ? nil : p
    }

    private static func clean(_ s: String?, _ max: Int) -> String {
        guard let s else { return "" }
        var kept = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0...8, 0x0b, 0x0c, 0x0e...0x1f, 0x7f: continue
            default: kept.append(u)
            }
        }
        return ReadingText.prefix16(String(kept).trimmingCharacters(in: .whitespacesAndNewlines), max)
    }

    func with(color: HighlightColour?, note: String?, updatedAt: String) -> ReadingAnnotation {
        ReadingAnnotation(id: id, kind: kind.rawValue, wordStart: Double(wordStart), wordEnd: Double(wordEnd),
                          color: (color ?? self.color)?.rawValue, excerpt: excerpt, note: note ?? self.note, page: page,
                          createdAt: createdAt, updatedAt: updatedAt)!
    }

    func moved(to start: Int, _ end: Int, updatedAt: String) -> ReadingAnnotation {
        ReadingAnnotation(id: id, kind: kind.rawValue, wordStart: Double(start), wordEnd: Double(end), color: color?.rawValue, excerpt: excerpt, note: note,
                          page: page, createdAt: createdAt, updatedAt: updatedAt)!
    }

    func deleted(at now: String) -> ReadingAnnotation {
        let at = ReadingStamp.later(now, than: stamp)
        return ReadingAnnotation(id: id, kind: kind.rawValue, wordStart: nil, createdAt: createdAt, updatedAt: at, deletedAt: at)!
    }
}

extension ReadingAnnotation: Codable {
    private enum Key: String, CodingKey {
        case id, kind, wordStart, wordEnd, color, excerpt, note, page, createdAt, updatedAt, deletedAt
    }

    /// Anything from outside goes through the same cleaning; what can't be an
    /// annotation throws (see `ReadingAnnotations.decode` for lists).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func text(_ k: Key) -> String? { try? c.decode(String.self, forKey: k) }
        func number(_ k: Key) -> Double? { try? c.decode(Double.self, forKey: k) }
        let page = text(.page) ?? number(.page).flatMap { $0.isFinite && abs($0) < 1e15 ? String(Int($0.rounded(.down))) : nil }
        guard let a = ReadingAnnotation(id: text(.id) ?? "", kind: text(.kind), wordStart: number(.wordStart), wordEnd: number(.wordEnd),
                                        color: text(.color), excerpt: text(.excerpt), note: text(.note), page: page,
                                        createdAt: text(.createdAt), updatedAt: text(.updatedAt), deletedAt: text(.deletedAt)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not an annotation"))
        }
        self = a
    }

    /// Every field, nulls included: the server and the other apps read them.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(wordStart, forKey: .wordStart)
        try c.encode(wordEnd, forKey: .wordEnd)
        try c.encode(color, forKey: .color)
        try c.encode(excerpt, forKey: .excerpt)
        try c.encode(note, forKey: .note)
        try c.encode(page, forKey: .page)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(deletedAt, forKey: .deletedAt)
    }
}

/// The rules on a document's list of annotations. Pure: each returns the new
/// list, tombstones included (the sync needs them); show `live` ones.
public enum ReadingAnnotations {
    private struct Lossy: Decodable {
        let value: ReadingAnnotation?
        init(from decoder: any Decoder) throws { value = try? ReadingAnnotation(from: decoder) }
    }

    /// A JSON list; entries that aren't annotations are dropped.
    public static func decode(_ data: Data) throws -> [ReadingAnnotation] {
        try JSONDecoder().decode([Lossy].self, from: data).compactMap(\.value)
    }

    public static func live(_ items: [ReadingAnnotation]) -> [ReadingAnnotation] { items.filter { !$0.isDeleted } }

    public static func sorted(_ items: some Sequence<ReadingAnnotation>) -> [ReadingAnnotation] {
        items.sorted { ($0.wordStart, $0.wordEnd, $0.id) < ($1.wordStart, $1.wordEnd, $1.id) }
    }

    /// The same order as JavaScript's `<` on strings.
    private static func order(_ a: String, _ b: String) -> Int {
        if a.utf16.elementsEqual(b.utf16) { return 0 }
        return a.utf16.lexicographicallyPrecedes(b.utf16) ? -1 : 1
    }

    private static func contentOrder(_ a: ReadingAnnotation, _ b: ReadingAnnotation) -> Int {
        var d = order(a.kind.rawValue, b.kind.rawValue)
        if d != 0 { return d }
        if a.wordStart != b.wordStart { return a.wordStart > b.wordStart ? 1 : -1 }
        if a.wordEnd != b.wordEnd { return a.wordEnd > b.wordEnd ? 1 : -1 }
        for (x, y) in [(a.color?.rawValue ?? "", b.color?.rawValue ?? ""), (a.excerpt, b.excerpt), (a.note, b.note),
                       (a.page ?? "", b.page ?? ""), (a.createdAt, b.createdAt)] {
            d = order(x, y)
            if d != 0 { return d }
        }
        return 0
    }

    /// Which copy of one annotation wins: the later change; at the same
    /// moment a deletion, then a fixed order.
    public static func newer(_ a: ReadingAnnotation, _ b: ReadingAnnotation) -> ReadingAnnotation {
        if a.stamp != b.stamp { return a.stamp > b.stamp ? a : b }
        if a.isDeleted != b.isDeleted { return a.isDeleted ? a : b }
        return contentOrder(a, b) >= 0 ? a : b
    }

    /// Union by id. The order of the arguments never changes the result.
    public static func merge(_ a: [ReadingAnnotation], _ b: [ReadingAnnotation]) -> [ReadingAnnotation] {
        var byId: [String: ReadingAnnotation] = [:]
        for item in a + b { byId[item.id] = byId[item.id].map { newer($0, item) } ?? item }
        return sorted(byId.values)
    }

    /// Highlight a range (positions, in either order). Highlights never
    /// overlap: highlighting over existing ones joins them into one, in the
    /// new colour, and keeps their notes.
    /// - Parameter excerptOf: the words of a range, for the joined highlight.
    public static func highlight(_ items: [ReadingAnnotation], id: String, wordStart: Int, wordEnd: Int, color: String,
                                 note: String = "", page: String? = nil, now: String,
                                 excerptOf: (_ start: Int, _ end: Int) -> String) -> (items: [ReadingAnnotation], id: String) {
        var start = min(wordStart, wordEnd)
        var end = max(wordStart, wordEnd)
        var touched: [ReadingAnnotation] = []
        // Growing over one highlight can reach the next: repeat until stable.
        var grew = true
        while grew {
            grew = false
            for a in items where !a.isDeleted && a.kind == .highlight && !touched.contains(where: { $0.id == a.id }) {
                guard a.wordStart / ReadingPosition.stride == start / ReadingPosition.stride, a.wordStart <= end, a.wordEnd >= start else { continue }
                touched.append(a)
                if a.wordStart < start || a.wordEnd > end { grew = true }
                start = min(start, a.wordStart)
                end = max(end, a.wordEnd)
            }
        }
        var notes: [String] = []
        for n in sorted(touched).map(\.note) + [note] where !n.isEmpty && !notes.contains(n) { notes.append(n) }
        let keep = touched.min { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        let joined = ReadingAnnotation(id: keep?.id ?? id, kind: "highlight", wordStart: Double(start), wordEnd: Double(end), color: color,
                                       excerpt: excerptOf(start, end), note: notes.joined(separator: "\n\n"),
                                       page: keep?.wordStart == start ? keep?.page ?? page : page,
                                       createdAt: keep?.createdAt ?? now,
                                       updatedAt: keep.map { ReadingStamp.later(now, than: $0.stamp) } ?? now)!
        var next = items.filter { $0.id != keep?.id }.map { a in touched.contains { $0.id == a.id } ? a.deleted(at: now) : a }
        next.append(joined)
        return (sorted(next), joined.id)
    }

    /// Change a highlight's colour or note.
    public static func edit(_ items: [ReadingAnnotation], id: String, color: HighlightColour? = nil, note: String? = nil,
                            now: String) -> [ReadingAnnotation] {
        sorted(items.map { a in
            a.id == id && !a.isDeleted ? a.with(color: color, note: note, updatedAt: ReadingStamp.later(now, than: a.stamp)) : a
        })
    }

    public static func delete(_ items: [ReadingAnnotation], id: String, now: String) -> [ReadingAnnotation] {
        items.map { $0.id == id && !$0.isDeleted ? $0.deleted(at: now) : $0 }
    }

    /// After a text was processed again: highlights whose words are somewhere
    /// else now go there. Nil when all of them are where they were.
    /// - Parameter words: the text document's words.
    public static func reanchored(_ items: [ReadingAnnotation], words: [String], now: String) -> [ReadingAnnotation]? {
        var changed = false
        let next = items.map { a -> ReadingAnnotation in
            guard !a.isDeleted, a.kind == .highlight,
                  let at = ReadingText.reanchor(words, start: a.wordStart, end: a.wordEnd, excerpt: a.excerpt), at.moved else { return a }
            changed = true
            return a.moved(to: at.start, at.end, updatedAt: ReadingStamp.later(now, than: a.stamp))
        }
        return changed ? sorted(next) : nil
    }

    /// The bookmarks on what is in view (positions, both ends included).
    public static func bookmarks(_ items: [ReadingAnnotation], from start: Int, to end: Int) -> [ReadingAnnotation] {
        items.filter { !$0.isDeleted && $0.kind == .bookmark && $0.wordStart >= start && $0.wordStart <= end }
    }

    /// Bookmark the page in view, or take its bookmarks off.
    public static func toggleBookmark(_ items: [ReadingAnnotation], id: String, from start: Int, to end: Int, excerpt: String = "",
                                      page: String? = nil, now: String) -> (items: [ReadingAnnotation], added: Bool) {
        let on = Set(bookmarks(items, from: start, to: end).map(\.id))
        if !on.isEmpty { return (items.map { on.contains($0.id) ? $0.deleted(at: now) : $0 }, false) }
        let added = ReadingAnnotation(id: id, kind: "bookmark", wordStart: Double(start), excerpt: excerpt, page: page,
                                      createdAt: now, updatedAt: now)!
        return (sorted(items + [added]), true)
    }

    /// Highlights, notes and bookmarks as Markdown, in reading order.
    public static func markdown(title: String, author: String = "", _ items: [ReadingAnnotation],
                                chapterOf: (ReadingAnnotation) -> String = { _ in "" }) -> String {
        func oneLine(_ s: String) -> String { ReadingText.split(s).joined(separator: " ") }
        var lines = ["# " + (oneLine(title).isEmpty ? "Untitled" : oneLine(title))]
        if !oneLine(author).isEmpty { lines += ["", oneLine(author)] }
        var chapter: String?
        for a in sorted(live(items)) {
            let c = oneLine(chapterOf(a))
            if c != chapter {
                chapter = c
                if !c.isEmpty { lines += ["", "## " + c] }
            }
            let page = a.page.map { " (page \($0))" } ?? ""
            guard a.kind == .highlight, let color = a.color else {
                lines += ["", "- Bookmark\(page)" + (a.excerpt.isEmpty ? "" : ": " + oneLine(a.excerpt))]
                continue
            }
            lines += ["", "> " + oneLine(a.excerpt), "", color.label + page]
            if !a.note.isEmpty { lines += [""] + a.note.components(separatedBy: "\n") }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
