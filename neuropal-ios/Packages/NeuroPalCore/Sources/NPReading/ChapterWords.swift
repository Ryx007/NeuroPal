// The words of one EPUB chapter as the voice needs them. They come from the
// reading page when it has the chapter ("tokens" and "quiet"), or straight
// from the chapter's file: with the phone locked there is no page, and the
// voice still has to go on through the book.
//
// The count from the file is the server's rule, line by line
// (neuropal-backend/src/services/epubWords.js), which is the page's own;
// scripts/make-epub-words.mjs writes what that file answers into
// Tests/NPReadingTests/Fixtures/epub-words.json.
import Foundation

public struct ChapterWords: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case word, picture, equation }

    public var words: [String] = []
    /// Only what isn't a plain word.
    public var kinds: [Int: Kind] = [:]
    /// The paragraph of every word.
    public var paragraphs: [Int32] = []
    /// Words that go on the one before without a space: "un" + "likely".
    public var glued: Set<Int> = []
    /// Words that count but aren't read aloud: hidden text, note numbers.
    public var quiet: [ClosedRange<Int>] = []

    public init() {}

    public func kind(_ i: Int) -> Kind { kinds[i] ?? .word }
    public var flow: ReadingFlow { ReadingFlow(words: words, paragraphs: paragraphs) { kinds[$0] != nil } }
}

extension ChapterWords {
    /// One pass over the chapter's file.
    public init(xhtml: String) {
        var parser = ChapterParser(Units(xhtml))
        parser.run()
        self = parser.out
    }
}

private struct ChapterParser {
    let s: Units
    var out = ChapterWords()

    /// The elements open around the text, for paragraphs and silence.
    private struct Open {
        let name: String
        let id: Int
        let block: Bool
        let hidden: Bool
        let note: Bool
        let link: Bool
    }
    private var stack: [Open] = []
    private var made = 0
    private var lastBlock = -1
    private var paragraph: Int32 = -1
    /// The text just before ended in the middle of a word.
    private var midWord = false

    init(_ s: Units) { self.s = s }

    private static let lt: UInt16 = 0x3c, gt: UInt16 = 0x3e, slash: UInt16 = 0x2f, bang: UInt16 = 0x21, question: UInt16 = 0x3f, amp: UInt16 = 0x26
    private static let quote: UInt16 = 0x22, apostrophe: UInt16 = 0x27, dash: UInt16 = 0x2d, hash: UInt16 = 0x23, semicolon: UInt16 = 0x3b, equals: UInt16 = 0x3d

    private static let blocks: Set<String> = ["p", "div", "li", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "figcaption", "td", "th", "dt", "dd", "pre",
                                              "section", "article", "aside"]
    private static let empty: Set<String> = ["area", "base", "br", "col", "embed", "hr", "input", "link", "meta", "param", "source", "track", "wbr"]
    private static let silent: Set<String> = ["script", "style", "noscript", "template"]
    /// What a note's silence doesn't reach past.
    private static let fresh: Set<String> = ["p", "div", "li", "section", "body"]

    // MARK: Looking around

    private func find(_ c: UInt16, _ from: Int) -> Int? {
        var i = from
        while i < s.count {
            if s[i] == c { return i }
            i += 1
        }
        return nil
    }

    private func has(_ word: StaticString, at i: Int, anyCase: Bool = false) -> Bool {
        let n = word.utf8CodeUnitCount
        guard i + n <= s.count else { return false }
        for k in 0..<n {
            let c = UInt16(word.utf8Start[k])
            guard s[i + k] == c || (anyCase && U.isLetter(s[i + k]) && s[i + k] | 32 == c) else { return false }
        }
        return true
    }

    /// The end of a tag that starts at `lt`, minding quoted attribute values.
    private func tagEnd(_ lt: Int) -> Int? {
        var quote: UInt16 = 0
        var i = lt + 1
        while i < s.count {
            let c = s[i]
            if quote != 0 {
                if c == quote { quote = 0 }
            } else if c == Self.quote || c == Self.apostrophe {
                quote = c
            } else if c == Self.gt {
                return i
            }
            i += 1
        }
        return nil
    }

    /// `/\sname\s*=\s*("…"|'…')/i` in the tag from `lt` to `gt`.
    private func attribute(_ name: StaticString, _ lt: Int, _ gt: Int) -> String? {
        var i = lt + 1
        while i < gt {
            guard U.isSpace(s[i]), has(name, at: i + 1, anyCase: true) else {
                i += 1
                continue
            }
            var k = i + 1 + name.utf8CodeUnitCount
            while k < gt, U.isSpace(s[k]) { k += 1 }
            guard k < gt, s[k] == Self.equals else {
                i += 1
                continue
            }
            k += 1
            while k < gt, U.isSpace(s[k]) { k += 1 }
            guard k < gt, s[k] == Self.quote || s[k] == Self.apostrophe, let end = find(s[k], k + 1), end <= gt else {
                i += 1
                continue
            }
            return ReadingEntities.decode(s[(k + 1)..<end]).string
        }
        return nil
    }

    // MARK: Words

    /// The paragraph the next words belong to.
    private mutating func enter() {
        let b = stack.last { $0.block }?.id ?? 0
        if b != lastBlock {
            lastBlock = b
            paragraph += 1
            midWord = false
        }
    }

    private var isQuiet: Bool { stack.last.map { $0.hidden || $0.note } ?? false }

    private mutating func add(_ word: String, _ kind: ChapterWords.Kind?) {
        let i = out.words.count
        out.words.append(word)
        out.paragraphs.append(paragraph)
        if let kind { out.kinds[i] = kind }
        if isQuiet {
            if let last = out.quiet.last, last.upperBound == i - 1 {
                out.quiet[out.quiet.count - 1] = last.lowerBound...i
            } else {
                out.quiet.append(i...i)
            }
        }
    }

    private mutating func text(_ from: Int, _ to: Int) {
        let t = ReadingEntities.decode(s[from..<to])
        guard t.contains(where: { !U.isSpace($0) }) else {
            if !t.isEmpty { midWord = false }
            return
        }
        enter()
        var i = 0
        while i < t.count {
            while i < t.count, U.isSpace(t[i]) { i += 1 }
            let start = i
            while i < t.count, !U.isSpace(t[i]) { i += 1 }
            guard i > start else { break }
            if start == 0, midWord { out.glued.insert(out.words.count) }
            add(t[start..<i].string, nil)
        }
        midWord = t.last.map { !U.isSpace($0) } ?? false
    }

    private mutating func atom(_ kind: ChapterWords.Kind) {
        enter()
        midWord = false
        add(kind == .equation ? "[equation]" : "[image]", kind)
    }

    /// Where the element whose tag ended before `from` is closed (its own
    /// kind can be inside it: an svg in an svg).
    private func closing(_ name: StaticString, _ from: Int) -> Int {
        var depth = 1
        var i = from
        while let lt = find(Self.lt, i) {
            var k = lt + 1
            let close = k < s.count && s[k] == Self.slash
            if close { k += 1 }
            var hit = false
            for start in [k, prefixEnd(k)].compactMap({ $0 }) where has(name, at: start, anyCase: true) {
                let after = start + name.utf8CodeUnitCount
                if after < s.count, U.isSpace(s[after]) || s[after] == Self.slash || s[after] == Self.gt { hit = true }
            }
            guard hit else {
                i = lt + 1
                continue
            }
            guard let gt = tagEnd(lt) else { return s.count }
            if close { depth -= 1 } else if s[gt - 1] != Self.slash { depth += 1 }
            if depth == 0 { return gt + 1 }
            i = gt + 1
        }
        return s.count
    }

    /// After "svg:" in `<svg:path`: `[A-Za-z][\w.-]*:`
    private func prefixEnd(_ i: Int) -> Int? {
        guard i < s.count, U.isLetter(s[i]) else { return nil }
        var k = i + 1
        while k < s.count, U.isLetter(s[k]) || U.isDigit(s[k]) || s[k] == U.underscore || s[k] == 0x2e || s[k] == Self.dash { k += 1 }
        return k < s.count && s[k] == 0x3a ? k + 1 : nil
    }

    // MARK: The pass

    mutating func run() {
        var i = 0
        // `/<body\b/i`
        var at = 0
        while let lt = find(Self.lt, at) {
            let after = lt + 5
            if has("body", at: lt + 1, anyCase: true), after >= s.count || !(U.isLetter(s[after]) || U.isDigit(s[after]) || s[after] == U.underscore) {
                i = tagEnd(lt).map { $0 + 1 } ?? s.count
                break
            }
            at = lt + 1
        }
        while i < s.count {
            guard let lt = find(Self.lt, i) else {
                text(i, s.count)
                break
            }
            guard lt + 1 < s.count, U.isLetter(s[lt + 1]) || s[lt + 1] == Self.slash || s[lt + 1] == Self.bang || s[lt + 1] == Self.question else {
                // a bare "<" is text
                text(i, lt + 1)
                i = lt + 1
                continue
            }
            let next = s[lt + 1]
            if lt > i { text(i, lt) }
            if has("<!--", at: lt) {
                var e = lt + 4
                while e < s.count, !has("-->", at: e) { e += 1 }
                i = min(s.count, e + 3)
                continue
            }
            let special = next == Self.bang || next == Self.question
            guard let gt = special ? find(Self.gt, lt) : tagEnd(lt) else { break }
            i = gt + 1
            if special { continue }
            let closes = next == Self.slash
            let name = tagName(closes ? lt + 2 : lt + 1, gt)
            if closes {
                if name == "body" { break }
                close(name)
                continue
            }
            let selfClosed = s[gt - 1] == Self.slash
            switch name {
            case "img", "svg", "math":
                let equation = name == "math" || attribute("class", lt, gt)?.lowercased().contains("math") == true
                open(name, lt, gt)
                atom(equation ? .equation : .picture)
                stack.removeLast()
                if name != "img", !selfClosed { i = closing(name == "svg" ? "svg" : "math", i) }
            case _ where Self.silent.contains(name) && !selfClosed:
                i = end(of: name, i)
            case "br":
                midWord = false
            case _ where !selfClosed && !Self.empty.contains(name):
                open(name, lt, gt)
            default:
                break
            }
        }
    }

    /// Lower case, without the prefixes that say nothing (`<m:math>`, `<svg:svg>`).
    private func tagName(_ from: Int, _ gt: Int) -> String {
        guard from < gt, U.isLetter(s[from]) else { return "" }
        var k = from
        while k < gt, !U.isSpace(s[k]), s[k] != Self.slash, s[k] != Self.gt { k += 1 }
        let name = s[from..<k].string.lowercased()
        for prefix in ["mml:", "svg:", "m:"] where name.hasPrefix(prefix) { return String(name.dropFirst(prefix.count)) }
        return name
    }

    /// Past `</name >`.
    private func end(of name: String, _ from: Int) -> Int {
        let want = Units(name)
        var i = from
        while let lt = find(Self.lt, i) {
            i = lt + 1
            guard i < s.count, s[i] == Self.slash, i + want.count < s.count else { continue }
            guard zip(s[(i + 1)...], want).allSatisfy({ $0 == $1 || (U.isLetter($0) && $0 | 32 == $1) }) else { continue }
            var k = i + 1 + want.count
            while k < s.count, U.isSpace(s[k]) { k += 1 }
            if k < s.count, s[k] == Self.gt { return k + 1 }
        }
        return s.count
    }

    // MARK: What the text is inside of

    private mutating func open(_ name: String, _ lt: Int, _ gt: Int) {
        made += 1
        let up = stack.last
        let style = attribute("style", lt, gt)?.lowercased().filter { !$0.isWhitespace } ?? ""
        let drawn = attribute("hidden", lt, gt) == nil && !hasBareHidden(lt, gt) && !style.contains("display:none") && !style.contains("visibility:hidden")
        let link = name == "a" && attribute("href", lt, gt) != nil
        let type = attribute("epub:type", lt, gt)?.split(whereSeparator: \.isWhitespace).contains("noteref") ?? false
        let note = type || attribute("role", lt, gt) == "doc-noteref" || (name == "a" && stack.contains { $0.name == "sup" })
            || (name == "sup" && stack.contains { $0.link })
        stack.append(Open(name: name, id: made, block: Self.blocks.contains(name), hidden: !drawn || up?.hidden == true,
                          note: note || (!Self.fresh.contains(name) && up?.note == true), link: link))
    }

    /// `<p hidden>` without a value.
    private func hasBareHidden(_ lt: Int, _ gt: Int) -> Bool {
        var i = lt + 1
        var quote: UInt16 = 0
        while i < gt {
            let c = s[i]
            if quote != 0 {
                if c == quote { quote = 0 }
            } else if c == Self.quote || c == Self.apostrophe {
                quote = c
            } else if U.isSpace(c), has("hidden", at: i + 1, anyCase: true) {
                let after = s[i + 7]
                if U.isSpace(after) || after == Self.gt || after == Self.slash { return true }
            }
            i += 1
        }
        return false
    }

    private mutating func close(_ name: String) {
        guard let at = stack.lastIndex(where: { $0.name == name }) else { return }
        stack.removeSubrange(at...)
    }
}

/// `&eacute;`, `&#233;` … as characters: the names the server knows.
enum ReadingEntities {
    private static let named: [Units: Units] = {
        var t: [Units: Units] = [:]
        func add(_ s: String) {
            for pair in s.split(separator: " ") {
                let p = pair.split(separator: "=", maxSplits: 1)
                t[Units(String(p[0]))] = Units(String(p[1]))
            }
        }
        for (k, v) in [("amp", "&"), ("lt", "<"), ("gt", ">"), ("quot", "\""), ("apos", "'"), ("nbsp", "\u{a0}"), ("ensp", "\u{2002}"), ("emsp", "\u{2003}"),
                       ("thinsp", "\u{2009}"), ("shy", "\u{ad}"), ("zwnj", "\u{200c}"), ("zwj", "\u{200d}")] { t[Units(k)] = Units(v) }
        add("ndash=– mdash=— hellip=… bull=• middot=· prime=′ Prime=″ lsquo=‘ rsquo=’ sbquo=‚ ldquo=“ rdquo=” bdquo=„ laquo=« raquo=» lsaquo=‹ rsaquo=›")
        add("copy=© reg=® trade=™ deg=° plusmn=± times=× divide=÷ minus=− micro=µ para=¶ sect=§ dagger=† Dagger=‡ euro=€ pound=£ yen=¥ cent=¢")
        add("frac12=½ frac14=¼ frac34=¾ sup1=¹ sup2=² sup3=³ ordf=ª ordm=º iexcl=¡ iquest=¿")
        add("Agrave=À Aacute=Á Acirc=Â Atilde=Ã Auml=Ä Aring=Å AElig=Æ Ccedil=Ç Egrave=È Eacute=É Ecirc=Ê Euml=Ë Igrave=Ì Iacute=Í Icirc=Î Iuml=Ï Ntilde=Ñ")
        add("Ograve=Ò Oacute=Ó Ocirc=Ô Otilde=Õ Ouml=Ö Oslash=Ø Ugrave=Ù Uacute=Ú Ucirc=Û Uuml=Ü szlig=ß agrave=à aacute=á acirc=â atilde=ã auml=ä aring=å")
        add("aelig=æ ccedil=ç egrave=è eacute=é ecirc=ê euml=ë igrave=ì iacute=í icirc=î iuml=ï ntilde=ñ ograve=ò oacute=ó ocirc=ô otilde=õ ouml=ö oslash=ø")
        add("ugrave=ù uacute=ú ucirc=û uuml=ü yuml=ÿ oelig=œ OElig=Œ scaron=š Scaron=Š alpha=α beta=β gamma=γ delta=δ epsilon=ε zeta=ζ eta=η theta=θ iota=ι")
        add("kappa=κ lambda=λ mu=μ nu=ν xi=ξ pi=π rho=ρ sigma=σ tau=τ phi=φ chi=χ psi=ψ omega=ω Gamma=Γ Delta=Δ Theta=Θ Lambda=Λ Pi=Π Sigma=Σ Phi=Φ Psi=Ψ")
        add("Omega=Ω infin=∞ part=∂ nabla=∇ sum=∑ prod=∏ int=∫ radic=√ asymp=≈ ne=≠ equiv=≡ le=≤ ge=≥ rarr=→ larr=← harr=↔ lang=⟨ rang=⟩")
        return t
    }()

    static func decode(_ s: ArraySlice<UInt16>) -> Units {
        guard s.contains(0x26) else { return Units(s) }
        var out = Units()
        out.reserveCapacity(s.count)
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == 0x26, let (new, end) = entity(s, i + 1) {
                out += new
                i = end
            } else {
                out.append(s[i])
                i += 1
            }
        }
        return out
    }

    /// What follows an "&", or nil when it isn't a known one.
    private static func entity(_ s: ArraySlice<UInt16>, _ from: Int) -> (Units, Int)? {
        var i = from
        guard i < s.endIndex else { return nil }
        guard s[i] == 0x23 else {
            guard U.isLetter(s[i]) else { return nil }
            while i < s.endIndex, i - from <= 32, U.isLetter(s[i]) || U.isDigit(s[i]) { i += 1 }
            guard i < s.endIndex, s[i] == 0x3b, let known = named[Units(s[from..<i])] else { return nil }
            return (known, i + 1)
        }
        i += 1
        let hex = i < s.endIndex && s[i] | 32 == 0x78
        if hex { i += 1 }
        var n: UInt32 = 0
        let first = i
        while i < s.endIndex, i - first < (hex ? 6 : 7) {
            let c = s[i] | (U.isLetter(s[i]) ? 32 : 0)
            if U.isDigit(c) { n = n * (hex ? 16 : 10) + UInt32(c - 48) } else if hex, (97...102).contains(c) { n = n * 16 + UInt32(c - 87) } else { break }
            i += 1
        }
        guard i > first, i < s.endIndex, s[i] == 0x3b else { return nil }
        let scalar = n > 0 ? Unicode.Scalar(n) : nil
        return (scalar.map { Units(String($0)) } ?? [0xfffd], i + 1)
    }
}
