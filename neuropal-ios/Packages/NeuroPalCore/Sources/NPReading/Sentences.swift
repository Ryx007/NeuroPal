// Sentences and paragraphs in a stream of words: a text document's, or the
// one an EPUB's page sends. Ported from packages/reader/src/text.js.
import Foundation

public enum ReadingSentence {
    private static let abbreviations = Set(
        ("e.g. i.e. etc. fig. figs. eq. eqs. ref. refs. al. dr. mr. mrs. ms. prof. vs. cf. approx. no. nos. vol. pp. p. sec. secs. ch. st. jr. sr. dept. "
            + "univ. ed. eds. resp. viz. ca. tab. thm. lem. def. prop. dott. sig. pag. ecc. bzw. z.b. usw. nr.").split(separator: " ").map(String.init))
    private static let closers = Set("\"”’)]»".utf16)
    private static let openers = Set("\"“‘([«".utf16)

    /// Does a sentence end with this word?
    /// - Parameter next: the word after it; nil or "" when that is an equation or there is none.
    public static func ends(_ word: String, next: String?) -> Bool {
        // Nearly every word is decided by its last byte: a letter ends nothing.
        guard let last = word.utf8.last else { return false }
        switch last {
        case 0x21, 0x22, 0x29, 0x2e, 0x3f, 0x5d, 0x99, 0x9d, 0xa6, 0xbb: break
        default: return false
        }
        let w = Units(word)
        var e = w.count
        while e > 0, closers.contains(w[e - 1]) { e -= 1 }
        guard e > 0 else { return false }
        if w[e - 1] == 0x21 || w[e - 1] == 0x3f || w[e - 1] == 0x2026 { return true }
        guard w[e - 1] == 0x2e else { return false }
        var s = 0
        while s < e, openers.contains(w[s]) { s += 1 }
        let bare = w[s..<e].string.lowercased()
        if abbreviations.contains(bare) { return false }
        let b = Units(bare)
        if b.count == 2, (97...122).contains(b[0]) { return false } // an initial
        if let first = next?.utf8.first, (97...122).contains(first) { return false } // "approx. three"
        return true
    }
}

/// Where sentences and paragraphs lie in a stream of words, and the steps
/// back and forward a player makes.
public struct ReadingFlow: Sendable {
    /// Is this word the last of its sentence?
    public let ends: [Bool]
    /// The paragraph of every word.
    public let paragraphs: [Int32]

    /// - Parameter atom: true for an equation or a picture.
    public init(words: [String], paragraphs: [Int32], atom: (Int) -> Bool) {
        self.paragraphs = paragraphs
        var out = [Bool](repeating: false, count: words.count)
        for i in words.indices {
            if i == words.count - 1 || paragraphs[i + 1] != paragraphs[i] {
                out[i] = true
            } else if !atom(i), ReadingSentence.ends(words[i], next: atom(i + 1) ? nil : words[i + 1]) {
                out[i] = true
            }
        }
        ends = out
    }

    private func clamped(_ i: Int) -> Int { min(max(0, i), max(0, ends.count - 1)) }

    public func sentenceStart(_ i: Int) -> Int {
        var s = clamped(i)
        while s > 0, !ends[s - 1] { s -= 1 }
        return s
    }

    public func sentence(at i: Int) -> ClosedRange<Int> {
        var e = clamped(i)
        while e < ends.count - 1, !ends[e] { e += 1 }
        return sentenceStart(i)...e
    }

    /// Like the back button of a player: to the start of this sentence, or
    /// of the one before when already there.
    public func sentenceBefore(_ i: Int) -> Int {
        let s = sentenceStart(i)
        return i - s >= 2 || s == 0 ? s : sentenceStart(s - 1)
    }

    public func sentenceAfter(_ i: Int) -> Int { min(max(0, ends.count - 1), sentence(at: i).upperBound + 1) }

    public func paragraphBefore(_ i: Int) -> Int {
        guard !paragraphs.isEmpty else { return 0 }
        func first(_ k: Int) -> Int {
            var s = k
            while s > 0, paragraphs[s - 1] == paragraphs[k] { s -= 1 }
            return s
        }
        let at = clamped(i)
        let s = first(at)
        return at - s >= 2 || s == 0 ? s : first(s - 1)
    }

    public func paragraphAfter(_ i: Int) -> Int {
        guard !paragraphs.isEmpty else { return 0 }
        var e = clamped(i)
        let p = paragraphs[e]
        while e < paragraphs.count - 1, paragraphs[e] == p { e += 1 }
        return e
    }
}
