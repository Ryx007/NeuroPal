// The reader's shared rules, ported from packages/reader/src/index.js (which
// explains each one) and checked case by case in Tests/NPReadingTests.
// Change the JavaScript first, run its sync script, then make this pass.
//
// Pure Foundation: `swift test --filter NPReadingTests` runs on Linux too.
import Foundation

/// A place in a document, in words. Text documents: the word's index. EPUB:
/// chapter × 1 000 000 + the word's index in that chapter.
public enum ReadingPosition {
    public static let stride = 1_000_000

    public static func pack(chapter: Int, word: Int) -> Int {
        max(0, chapter) * stride + min(max(word, 0), stride - 1)
    }

    public static func unpack(_ position: Int) -> (chapter: Int, word: Int) {
        let p = max(0, position)
        return (p / stride, p % stride)
    }
}

/// All chapters of a document laid end to end, in words.
public struct ReadingTimeline: Sendable, Equatable {
    public let isEpub: Bool
    public let lengths: [Int]
    public let starts: [Int]
    public let total: Int

    public init(isEpub: Bool, chapterWords: [Int]) {
        self.isEpub = isEpub
        lengths = chapterWords.map { max(isEpub ? 1 : 0, $0) }
        var starts: [Int] = []
        var total = 0
        for n in lengths {
            starts.append(total)
            total += n
        }
        self.starts = starts
        self.total = total
    }

    /// Position → offset in the timeline (0 … total-1).
    public func offset(of position: Int) -> Int {
        guard total > 0 else { return 0 }
        guard isEpub else { return min(max(position, 0), total - 1) }
        let (chapter, word) = ReadingPosition.unpack(position)
        guard chapter < lengths.count else { return total - 1 }
        return starts[chapter] + min(word, lengths[chapter] - 1)
    }

    public func chapter(atOffset offset: Int) -> Int {
        var lo = 0
        var hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        while lo > 0, lengths[lo] == 0 { lo -= 1 }
        return max(0, lo)
    }

    public func position(atOffset offset: Int) -> Int {
        guard total > 0 else { return 0 }
        let o = min(max(offset, 0), total - 1)
        guard isEpub else { return o }
        let c = chapter(atOffset: o)
        return ReadingPosition.pack(chapter: c, word: o - starts[c])
    }

    public func chapter(of position: Int) -> Int { chapter(atOffset: offset(of: position)) }

    /// 0 at the first word, 1 at the last.
    public func fraction(of position: Int) -> Double {
        total <= 1 ? 0 : Double(offset(of: position)) / Double(total - 1)
    }

    public func position(atFraction fraction: Double) -> Int {
        let f = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        return position(atOffset: Int((f * Double(max(0, total - 1)) + 0.5).rounded(.down)))
    }

    /// 0…100. Only the last word is 100.
    public func percent(of position: Int) -> Int {
        let f = fraction(of: position)
        return f >= 1 ? 100 : min(99, Int((f * 100 + 1e-9).rounded(.down)))
    }

    public func wordsLeftInChapter(from position: Int) -> Int {
        guard total > 0 else { return 0 }
        let o = offset(of: position)
        let c = chapter(atOffset: o)
        return max(0, starts[c] + lengths[c] - o - 1)
    }

    public func wordsLeftInBook(from position: Int) -> Int {
        total <= 0 ? 0 : max(0, total - offset(of: position) - 1)
    }
}

/// The document's page numbers: printed ones when it has them, else one page
/// per 250 words. They never change with the font size or the screen.
public struct ReadingPages: Sendable, Equatable {
    public static let wordsPerPage = 250

    public struct Anchor: Sendable, Equatable {
        public let label: String
        public let offset: Int
    }

    public let timeline: ReadingTimeline
    /// The document's own (printed) page numbers.
    public let isReal: Bool
    public let anchors: [Anchor]
    public let count: Int
    public let last: String

    /// - Parameter anchors: where each printed page starts.
    public init(_ timeline: ReadingTimeline, anchors: [(label: String, position: Int)] = [], pageCount: Int = 0) {
        self.timeline = timeline
        let list = anchors.enumerated()
            .map { (i, a) in (anchor: Anchor(label: a.label.trimmingCharacters(in: .whitespacesAndNewlines),
                                            offset: timeline.offset(of: a.position)), order: i) }
            .filter { !$0.anchor.label.isEmpty }
            .sorted { ($0.anchor.offset, $0.order) < ($1.anchor.offset, $1.order) }
        var real: [Anchor] = []
        for (a, _) in list where real.last?.label != a.label { real.append(a) }
        if real.count >= 2, timeline.total > 0, let end = real.last {
            let n = max(pageCount, Self.number(end.label) ?? 0)
            isReal = true
            self.anchors = real
            count = n == 0 ? real.count : n
            last = n == 0 ? end.label : String(n)
        } else {
            let n = max(1, (timeline.total + Self.wordsPerPage - 1) / Self.wordsPerPage)
            isReal = false
            self.anchors = []
            count = n
            last = String(n)
        }
    }

    private static func number(_ label: String) -> Int? {
        !label.isEmpty && label.utf8.allSatisfy { (48...57).contains($0) } ? Int(label) : nil
    }

    /// Which page a position is on, counted from 0 (to tell near from far;
    /// what the person reads is `label`).
    public func ordinal(at position: Int) -> Int {
        let o = timeline.offset(of: position)
        guard isReal else { return min(max(o / Self.wordsPerPage, 0), count - 1) }
        var lo = 0
        var hi = anchors.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if anchors[mid].offset <= o { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    /// The label of the page a position is on: "12", "xiv".
    public func label(at position: Int) -> String {
        let n = ordinal(at: position)
        return isReal ? anchors[n].label : String(n + 1)
    }

    /// "Page 12 of 210"
    public func text(at position: Int) -> String { "Page \(label(at: position)) of \(last)" }

    /// Where a page starts, for "Go to page". Nil when there's no such page.
    public func position(ofPage label: String) -> Int? {
        let want = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !want.isEmpty, timeline.total > 0 else { return nil }
        let n = Self.number(want)
        if isReal {
            if let a = anchors.first(where: { $0.label.lowercased() == want.lowercased() }) {
                return timeline.position(atOffset: a.offset)
            }
            guard let n, n >= 1, n <= count else { return nil }
            // A page without text of its own (a full-page figure): the one before.
            let hit = anchors.last { (Self.number($0.label) ?? Int.max) <= n } ?? anchors[0]
            return timeline.position(atOffset: hit.offset)
        }
        guard let n, n >= 1, n <= count else { return nil }
        return timeline.position(atOffset: (n - 1) * Self.wordsPerPage)
    }
}

// MARK: - Time left and the status line

public enum ReadingStatus: String, CaseIterable, Codable, Sendable {
    case page, chapter, book, percent, none

    public var next: ReadingStatus {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    /// "<1 min", "12 min", "1 h 5 min", "14 h"
    public static func duration(words: Double, wordsPerMinute wpm: Double) -> String {
        let minutes = max(0, words) / max(40, wpm.isFinite ? wpm : 180)
        if minutes < 1 { return "<1 min" }
        let m = Int((minutes + 0.5).rounded(.down))
        if m < 60 { return "\(m) min" }
        let h = m / 60
        let rest = m % 60
        if h >= 10 || rest == 0 { return "\(rest >= 30 && h >= 10 ? h + 1 : h) h" }
        return "\(h) h \(rest) min"
    }

    /// The one line under the page.
    public func text(_ pages: ReadingPages, at position: Int, wordsPerMinute wpm: Double) -> String {
        let t = pages.timeline
        guard self != .none, t.total > 0 else { return "" }
        switch self {
        case .chapter:
            return Self.duration(words: Double(t.wordsLeftInChapter(from: position)), wordsPerMinute: wpm) + " left in chapter"
        case .book:
            return Self.duration(words: Double(t.wordsLeftInBook(from: position)), wordsPerMinute: wpm) + " left in book"
        case .percent:
            return "\(t.percent(of: position))%"
        case .page, .none:
            return pages.text(at: position)
        }
    }
}

// MARK: - Picking up where you left off

/// Times as the annotations and places store them: ISO 8601 in UTC with
/// milliseconds. The same length always, so they compare as text.
public enum ReadingStamp {
    public static func string(_ date: Date) -> String {
        // (nearest: …001 ms is …000.9999 in a Double)
        string(milliseconds: Int((date.timeIntervalSince1970 * 1000).rounded()))
    }

    static func string(milliseconds ms: Int) -> String {
        let days = Int((Double(ms) / 86_400_000).rounded(.down))
        let rest = ms - days * 86_400_000
        // Days since 1970 → year, month, day (Howard Hinnant's civil calendar).
        let z = days + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return "\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))T\(pad(rest / 3_600_000, 2)):\(pad(rest / 60_000 % 60, 2)):\(pad(rest / 1000 % 60, 2)).\(pad(rest % 1000, 3))Z"
    }

    /// Nil for anything that isn't exactly in the stored form.
    static func milliseconds(_ s: String?) -> Int? {
        guard let s else { return nil }
        let u = Array(s.utf8)
        guard u.count == 24, u[4] == 45, u[7] == 45, u[10] == 84, u[13] == 58, u[16] == 58, u[19] == 46, u[23] == 90 else { return nil }
        func num(_ from: Int, _ to: Int) -> Int? {
            var n = 0
            for c in u[from..<to] {
                guard (48...57).contains(c) else { return nil }
                n = n * 10 + Int(c - 48)
            }
            return n
        }
        guard let y = num(0, 4), let m = num(5, 7), let d = num(8, 10), let h = num(11, 13), let min = num(14, 16),
              let sec = num(17, 19), let ms = num(20, 23) else { return nil }
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        return ((days * 24 + h) * 60 + min) * 60_000 + sec * 1000 + ms
    }

    public static func isValid(_ s: String?) -> Bool { milliseconds(s) != nil }

    /// A change stamp that beats the one it replaces, whatever this device's
    /// clock says.
    public static func later(_ now: String, than previous: String?) -> String {
        guard let previous, now <= previous, let ms = milliseconds(previous) else { return now }
        return string(milliseconds: ms + 1)
    }
}

public struct ReadingPlace: Codable, Sendable, Equatable {
    public var position: Int
    /// See `ReadingStamp`.
    public var at: String

    public init(position: Int, at: String) {
        self.position = position
        self.at = at
    }

    /// Two known places in one document (this device's, the server's): the
    /// later one wins.
    public static func newer(_ a: ReadingPlace?, _ b: ReadingPlace?) -> ReadingPlace? {
        guard let a, ReadingStamp.isValid(a.at) else {
            if let b, ReadingStamp.isValid(b.at) { return b }
            return a ?? b
        }
        guard let b, ReadingStamp.isValid(b.at) else { return a }
        if a.at != b.at { return a.at > b.at ? a : b }
        return a.position >= b.position ? a : b
    }

    /// Offer "Catch me up": away for 20 hours or more, somewhere in the middle.
    public static func offersRecap(lastReadAt: String?, now: String, fraction: Double) -> Bool {
        guard let from = ReadingStamp.milliseconds(lastReadAt), let to = ReadingStamp.milliseconds(now) else { return false }
        return to - from >= 20 * 3_600_000 && fraction >= 0.05 && fraction < 0.98
    }
}
