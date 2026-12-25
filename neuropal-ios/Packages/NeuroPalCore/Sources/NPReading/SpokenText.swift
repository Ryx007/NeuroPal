// What the voice reads: for every word what to say, cut into utterances at
// paragraphs (long ones at the end of a sentence).
import Foundation

public struct SpokenText: Sendable {
    /// What the voice does with an equation.
    public enum Equations: String, CaseIterable, Codable, Sendable {
        /// Says "equation".
        case name
        /// Reads it out: "E equals h bar omega".
        case read
        case skip
    }

    /// "" = nothing.
    public let speech: [String]
    public let glued: Set<Int>
    public let flow: ReadingFlow
    /// The utterances: ascending, without gaps.
    public let units: [Range<Int>]
    /// Seconds of quiet after each.
    public let pauses: [Double]

    public var count: Int { speech.count }

    /// An utterance is broken at the next end of a sentence after this many words.
    static let longUnit = 60

    private init(speech: [String], glued: Set<Int>, flow: ReadingFlow, heading: (Int32) -> Bool) {
        self.speech = speech
        self.glued = glued
        self.flow = flow
        var units: [Range<Int>] = []
        var pauses: [Double] = []
        var from = 0
        for i in speech.indices where flow.ends[i] {
            let last = i == speech.count - 1 || flow.paragraphs[i + 1] != flow.paragraphs[i]
            guard last || i + 1 - from >= Self.longUnit else { continue }
            units.append(from..<(i + 1))
            pauses.append(!last ? 0.05 : heading(flow.paragraphs[i]) ? 0.6 : 0.35)
            from = i + 1
        }
        self.units = units
        self.pauses = pauses
    }

    public init(_ document: TextDocument, equations: Equations = .name) {
        var speech = document.words
        for e in document.equations { speech[e.word] = Self.say(equations, tex: e.tex) }
        self.init(speech: speech, glued: [], flow: document.flow) { document.paragraphs[Int($0)].kind == .heading }
    }

    public init(_ chapter: ChapterWords, equations: Equations = .name) {
        var speech = chapter.words
        for (i, kind) in chapter.kinds where i < speech.count { speech[i] = kind == .equation ? Self.say(equations, tex: nil) : "" }
        for r in chapter.quiet { for i in r where i < speech.count { speech[i] = "" } }
        self.init(speech: speech, glued: chapter.glued, flow: chapter.flow) { _ in false }
    }

    private static func say(_ how: Equations, tex: String?) -> String {
        switch how {
        case .name: return "equation"
        case .skip: return ""
        case .read: return tex.map(ReadingMath.spoken) ?? "equation"
        }
    }

    /// The first word from here on that says something; nil when nothing does.
    public func firstSpoken(from word: Int) -> Int? { speech[min(max(0, word), speech.count)...].firstIndex { !$0.isEmpty } }

    /// The utterance holding a word.
    public func unit(at word: Int) -> Int {
        var lo = 0
        var hi = units.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if units[mid].lowerBound <= word { lo = mid } else { hi = mid - 1 }
        }
        return max(0, lo)
    }

    /// One utterance's text, and where each word lies in it.
    public struct Utterance: Sendable, Equatable {
        public let text: String
        /// UTF-16 offset of each spoken word, and its number.
        public let offsets: [Int]
        public let words: [Int]

        /// The word at a place in the text.
        public func word(at location: Int) -> Int {
            var lo = 0
            var hi = offsets.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if offsets[mid] <= location { lo = mid } else { hi = mid - 1 }
            }
            return words[lo]
        }
    }

    /// Nil when there is nothing to say (pictures only).
    public func utterance(_ unit: Int, from word: Int = 0) -> Utterance? {
        var text = ""
        var length = 0
        var offsets: [Int] = []
        var words: [Int] = []
        for w in max(units[unit].lowerBound, min(word, units[unit].upperBound))..<units[unit].upperBound {
            let say = speech[w]
            if say.isEmpty { continue }
            if !text.isEmpty, !(glued.contains(w) && words.last == w - 1) {
                text += " "
                length += 1
            }
            offsets.append(length)
            words.append(w)
            text += say
            length += say.utf16.count
        }
        return words.isEmpty ? nil : Utterance(text: text, offsets: offsets, words: words)
    }

    /// How many of the words from here on make about this many minutes at a speed.
    public static func words(minutes: Double, wordsPerMinute wpm: Double) -> Int { Int(minutes * max(60, wpm)) }
}
