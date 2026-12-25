// What the server's AI writes, taken apart for the screen: Markdown as
// blocks, a quiz as questions and answers, a deck of cards. All of it is
// untrusted text: nothing here ever becomes a link or runs.
import Foundation

public enum AnswerBlock: Sendable, Equatable {
    case heading(Int, String)
    case paragraph(String)
    /// `marker`: "•" or "3."
    case item(depth: Int, marker: String, String)
    case quote(String)
    case code(String)
    /// An equation on its own, in plain characters.
    case equation(String)
    case table([[String]])

    /// The text of each still has inline Markdown (bold, italic, code), with
    /// equations already in plain characters.
    public static func parse(_ markdown: String) -> [AnswerBlock] {
        var out: [AnswerBlock] = []
        var paragraph: [String] = []
        var code: [String]?
        func flush() {
            if !paragraph.isEmpty { out.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        let lines = String(markdown.prefix(120_000)).replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        var i = 0
        while i < lines.count {
            let raw = lines[i]
            i += 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if let c = code {
                    out.append(.code(c.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil {
                code?.append(String(raw))
                continue
            }
            if line.isEmpty {
                flush()
                continue
            }
            // $$ … $$ over one line or several
            if line.hasPrefix("$$") || line.hasPrefix("\\[") {
                let close = line.hasPrefix("$$") ? "$$" : "\\]"
                var tex = String(line.dropFirst(2))
                var end = tex.range(of: close)
                while end == nil, i < lines.count, tex.utf8.count < 4000 {
                    tex += " " + lines[i]
                    i += 1
                    end = tex.range(of: close)
                }
                if let end, tex[end.upperBound...].allSatisfy(\.isWhitespace) {
                    flush()
                    out.append(.equation(ReadingMath.text(String(tex[..<end.lowerBound]))))
                } else {
                    paragraph.append(plainEquations(line))
                }
                continue
            }
            let hashes = line.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), line.dropFirst(hashes).first == " " {
                flush()
                let title = line.dropFirst(hashes).trimmingCharacters(in: CharacterSet(charactersIn: " #"))
                if !title.isEmpty { out.append(.heading(hashes, plainEquations(title.replacingOccurrences(of: "**", with: "")))) }
                continue
            }
            if line.count >= 3, line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" || $0 == " " }) {
                flush()
                continue
            }
            if line.hasPrefix("|"), line.dropFirst().contains("|") {
                flush()
                var rows: [[String]] = []
                i -= 1
                while i < lines.count {
                    let l = lines[i].trimmingCharacters(in: .whitespaces)
                    guard l.hasPrefix("|") else { break }
                    i += 1
                    let cells = l.trimmingCharacters(in: CharacterSet(charactersIn: "|")).split(separator: "|", omittingEmptySubsequences: false)
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    if cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { continue }
                    rows.append(cells.map(plainEquations))
                }
                if !rows.isEmpty { out.append(.table(rows)) }
                continue
            }
            if line.hasPrefix(">") {
                flush()
                out.append(.quote(plainEquations(line.dropFirst().trimmingCharacters(in: .whitespaces))))
                continue
            }
            if let (marker, rest) = listMarker(line) {
                flush()
                let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                out.append(.item(depth: min(3, indent / 2), marker: marker, plainEquations(rest)))
                continue
            }
            paragraph.append(plainEquations(line))
        }
        if let code { out.append(.code(code.joined(separator: "\n"))) }
        flush()
        return out
    }

    private static func listMarker(_ line: String) -> (String, String)? {
        if let first = line.first, "-*+•".contains(first), line.dropFirst().first == " " {
            return ("•", line.dropFirst(2).trimmingCharacters(in: .whitespaces))
        }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let dot = rest.first, dot == "." || dot == ")", rest.dropFirst().first == " " else { return nil }
        return ("\(digits).", rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
    }

    /// `$…$` and `\(…\)` in one line as plain characters, safe from Markdown's marks.
    public static func plainEquations(_ line: String) -> String {
        let s = line.contains("\\(") ? line.replacingOccurrences(of: "\\(", with: "$").replacingOccurrences(of: "\\)", with: "$") : line
        guard s.contains("$") else { return s }
        let u = Units(s)
        var out = ""
        var at = 0
        while let m = ReadingMath.next(in: u, from: at) {
            out += u[at..<m.start].string
            for c in ReadingMath.text(m.tex) {
                if "*_`[]\\~<".contains(c) { out += "\\" }
                out.append(c)
            }
            at = m.end
        }
        return out + u[at...].string
    }

    /// The whole answer without marks (to copy, to read out).
    public static func plain(_ markdown: String) -> String {
        func bare(_ s: String) -> String {
            var t = s
            for mark in ["**", "__", "`"] { t = t.replacingOccurrences(of: mark, with: "") }
            return t.replacingOccurrences(of: "\\\\([*_`\\[\\]\\\\~<])", with: "$1", options: .regularExpression)
        }
        return parse(markdown).map { block in
            switch block {
            case .heading(_, let s), .paragraph(let s), .quote(let s): return bare(s)
            case .item(let depth, let marker, let s): return String(repeating: "  ", count: depth) + "\(marker) \(bare(s))"
            case .code(let s), .equation(let s): return s
            case .table(let rows): return rows.map { $0.map(bare).joined(separator: "\t") }.joined(separator: "\n")
            }
        }.joined(separator: "\n\n")
    }
}

/// The quiz the server writes: numbered questions, each tagged [easy],
/// [medium] or [hard] and followed by its answer. Ported from the web app's
/// study/quizParse.ts; nil when the text doesn't hold that shape (then it is
/// shown as it came).
public struct StudyQuiz: Sendable, Equatable {
    public struct Question: Sendable, Equatable, Identifiable {
        public let id: Int
        public let number: Int
        public let level: String?
        /// Markdown, both.
        public let question: String
        public let answer: String
    }

    public let intro: String
    public let questions: [Question]

    private struct Pattern {
        let re: NSRegularExpression
        init(_ p: String) { re = try! NSRegularExpression(pattern: p, options: [.caseInsensitive]) }
        func first(_ s: String) -> NSTextCheckingResult? { re.firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) }
        func replace(_ s: String, with t: String = "") -> String {
            guard let m = first(s), let r = Range(m.range, in: s) else { return s }
            return s.replacingCharacters(in: r, with: t)
        }
    }

    private static let levelTag = Pattern("[\\[(](easy|medium|hard)[\\])]")
    private static let questionHead = Pattern("^(?:(?:question|q)\\s*(\\d{1,2})\\s*[.):]?|(\\d{1,2})\\s*[.):])")
    private static let answerHead = Pattern("^(?:answer|ans\\.?|a(?=\\s*[:：]))\\s*(?:\\*\\*|__|\\*|_)?\\s*[:：.]")
    private static let inlineAnswer = Pattern("(?:\\*\\*|__)\\s*answer\\s*[:：]?\\s*(?:\\*\\*|__)\\s*[:：]?|\\banswer\\s*[:：]")
    private static let blockMark = Pattern("^(?:#{1,6}\\s+|>\\s?)")
    private static let bullet = Pattern("^[-*+]\\s+(?=\\S)")
    private static let opening = Pattern("^(\\*\\*|__|\\*|_)(?=\\S)")

    private static func trim(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A line without its block marks and the emphasis it opens with.
    private static func bare(_ line: String) -> (text: String, wrap: String) {
        var s = String(line.drop { $0.isWhitespace })
        s = bullet.replace(blockMark.replace(s))
        guard let m = opening.first(s), let r = Range(m.range(at: 1), in: s) else { return (s, "") }
        let wrap = String(s[r])
        return (String(s.dropFirst(wrap.count)), wrap)
    }

    private static func number(_ line: String) -> Int? {
        let t = bare(line).text
        guard let m = questionHead.first(t) else { return nil }
        for i in 1...2 { if let r = Range(m.range(at: i), in: t) { return Int(t[r]) } }
        return nil
    }

    private static func answer(_ line: String) -> String? {
        let b = bare(line)
        guard let m = answerHead.first(b.text), let r = Range(m.range, in: b.text) else { return nil }
        var rest = String(b.text[r.upperBound...])
        // "**Answer:** …": the emphasis that opened before "Answer" closes right after it.
        let inner = rest.drop { $0.isWhitespace }
        if !b.wrap.isEmpty, inner.hasPrefix(b.wrap) { rest = String(inner.dropFirst(b.wrap.count)) }
        return trim(rest)
    }

    private static func question(_ line: String) -> (text: String, level: String?) {
        let b = bare(line)
        var s = questionHead.replace(b.text)
        var wrap = b.wrap
        let inner = s.drop { $0.isWhitespace }
        if !wrap.isEmpty, inner.hasPrefix(wrap) {
            // "**1.** What…": the emphasis only held the number.
            s = String(inner.dropFirst(wrap.count))
            wrap = ""
        }
        var level: String?
        if let m = levelTag.first(s), let whole = Range(m.range, in: s), let name = Range(m.range(at: 1), in: s) {
            level = s[name].lowercased()
            // The tag's own emphasis and a dash or colon after it go too.
            var before = s[..<whole.lowerBound]
            while let c = before.last, c == "*" || c == "_" { before.removeLast() }
            let after = s[whole.upperBound...].drop { $0 == "*" || $0 == "_" }.drop { $0.isWhitespace || ":–—-".contains($0) }
            s = "\(before) \(after)"
        }
        s = ReadingText.split(s).joined(separator: " ")
        if !wrap.isEmpty, s.hasSuffix(wrap) { s = trim(s.dropLast(wrap.count)) }
        // A bold run the tag cut in half: drop the stray marker.
        if s.components(separatedBy: "**").count % 2 == 0, let r = s.range(of: "**", options: .backwards), !s[r.upperBound...].contains("*") {
            s.removeSubrange(r)
        }
        return (trim(s), level)
    }

    /// Numbers inside an answer ("1. … 2. …" steps) don't start questions:
    /// when the questions carry level tags only tagged lines do, and otherwise
    /// only the next number in sequence.
    public init?(_ markdown: String) {
        let lines = ReadingText.prefix16(markdown, 60_000).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        let byTag = lines.filter { Self.number($0) != nil && Self.levelTag.first($0) != nil }.count >= 2
        var intro: [String] = []
        var drafts: [(number: Int, level: String?, q: [String], a: [String]?)] = []
        for line in lines {
            if let n = Self.number(line), byTag ? Self.levelTag.first(line) != nil : drafts.isEmpty || n == drafts[drafts.count - 1].number + 1 {
                let (text, level) = Self.question(line)
                if let m = Self.inlineAnswer.first(text), m.range.location > 0, let r = Range(m.range, in: text) {
                    drafts.append((n, level, [Self.trim(text[..<r.lowerBound])], [Self.trim(text[r.upperBound...])]))
                } else {
                    drafts.append((n, level, [text], nil))
                }
                continue
            }
            guard !drafts.isEmpty else {
                intro.append(line)
                continue
            }
            let last = drafts.count - 1
            if drafts[last].a != nil {
                drafts[last].a?.append(line)
            } else if let rest = Self.answer(line) {
                drafts[last].a = [rest]
            } else {
                drafts[last].q.append(line)
            }
        }
        let items = drafts.enumerated().map { i, d in
            Question(id: i, number: d.number, level: d.level, question: Self.trim(d.q.joined(separator: "\n")), answer: Self.trim((d.a ?? []).joined(separator: "\n")))
        }
        guard !items.isEmpty, items.filter({ !$0.answer.isEmpty && !$0.question.isEmpty }).count * 2 >= items.count else { return nil }
        self.intro = Self.trim(intro.joined(separator: "\n"))
        questions = items.filter { !$0.question.isEmpty }
    }
}

/// Flashcards for one document, and how far the person is with them.
public struct StudyDeck: Codable, Sendable, Equatable {
    public struct Card: Codable, Sendable, Equatable {
        public let front: String
        public let back: String
        public init(front: String, back: String) {
            self.front = front
            self.back = back
        }
    }

    public let cards: [Card]
    public let madeAt: Date
    /// Cards still to go, in order.
    public private(set) var queue: [Int]
    /// Cards put away with "Got it".
    public private(set) var recalled = 0

    /// Nil without a usable card.
    public init?(_ cards: [Card], madeAt: Date) {
        let clean = cards.map { Card(front: $0.front.trimmingCharacters(in: .whitespacesAndNewlines), back: $0.back.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.front.isEmpty && !$0.back.isEmpty }.prefix(40)
        guard !clean.isEmpty else { return nil }
        self.cards = Array(clean)
        self.madeAt = madeAt
        queue = Array(clean.indices)
    }

    public var current: Card? { queue.first.flatMap { cards.indices.contains($0) ? cards[$0] : nil } }

    /// "Again" brings the card back at the end, "Got it" puts it away.
    public mutating func grade(gotIt: Bool) {
        guard !queue.isEmpty else { return }
        let card = queue.removeFirst()
        if gotIt { recalled += 1 } else { queue.append(card) }
    }

    public mutating func restart(_ order: [Int]) {
        queue = order.filter(cards.indices.contains)
        recalled = 0
    }
}
