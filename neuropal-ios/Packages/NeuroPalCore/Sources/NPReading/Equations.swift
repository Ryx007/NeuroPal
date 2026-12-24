// Equations in a document's text: where they are, and how they read without
// typesetting. Ported from packages/reader/src/text.js, checked against
// Tests/NPReadingTests/Fixtures/text-cases.json. Places are UTF-16 offsets,
// as in JavaScript.
import Foundation

typealias Units = [UInt16]

extension Units {
    init(_ s: String) { self = Array(s.utf16) }
    var string: String { String(decoding: self, as: UTF16.self) }
}

extension ArraySlice where Element == UInt16 {
    var string: String { String(decoding: self, as: UTF16.self) }
}

/// The ASCII characters the rules look for, as UTF-16 code units.
enum U {
    static let newline: UInt16 = 0x0a, space: UInt16 = 0x20, dollar: UInt16 = 0x24, openParen: UInt16 = 0x28
    static let openBracket: UInt16 = 0x5b, backslash: UInt16 = 0x5c, closeBracket: UInt16 = 0x5d
    static let caret: UInt16 = 0x5e, underscore: UInt16 = 0x5f, openBrace: UInt16 = 0x7b, pipe: UInt16 = 0x7c, closeBrace: UInt16 = 0x7d

    /// JavaScript's `\s`.
    static func isSpace(_ c: UInt16) -> Bool {
        switch c {
        case 0x20, 0x09...0x0d, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, 0xfeff: return true
        default: return false
        }
    }
    static func isLetter(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) }
    static func isDigit(_ c: UInt16) -> Bool { c >= 48 && c <= 57 }

    static func trimmed(_ s: some BidirectionalCollection<UInt16>) -> Units {
        guard let a = s.firstIndex(where: { !isSpace($0) }), let b = s.lastIndex(where: { !isSpace($0) }) else { return [] }
        return Units(s[a...b])
    }

    /// White space made single spaces, none at the ends.
    static func squeezed(_ s: some Sequence<UInt16>) -> Units {
        var out = Units()
        var gap = false
        for c in s {
            if isSpace(c) {
                gap = true
                continue
            }
            if gap, !out.isEmpty { out.append(space) }
            gap = false
            out.append(c)
        }
        return out
    }
}

public struct ReadingEquation: Sendable, Equatable {
    public let start: Int
    /// One past the last.
    public let end: Int
    public let tex: String
    public let display: Bool
}

public enum ReadingMath {
    /// The next equation at or after `from`, the way Pandoc finds them: no
    /// space just inside the dollars and no digit right after the closing
    /// one, so "$12 now or $8 later" is money. An escaped \$ is a dollar.
    public static func next(in s: String, from: Int = 0) -> ReadingEquation? { next(in: Units(s), from: from) }

    static func next(in s: Units, from: Int = 0) -> ReadingEquation? {
        let n = s.count
        func dollar(_ from: Int) -> Int? {
            var i = from
            while i < n {
                if s[i] == U.dollar { return i }
                i += 1
            }
            return nil
        }
        func pair(_ from: Int) -> Int? {
            var i = from
            while i + 1 < n {
                if s[i] == U.dollar, s[i + 1] == U.dollar { return i }
                i += 1
            }
            return nil
        }
        var at = dollar(from)
        while let i = at {
            if i > 0, s[i - 1] == U.backslash {
                at = dollar(i + 1)
                continue
            }
            if i + 1 < n, s[i + 1] == U.dollar {
                guard let close = pair(i + 2) else { return nil }
                let tex = U.trimmed(s[(i + 2)..<close])
                if !tex.isEmpty { return ReadingEquation(start: i, end: close + 2, tex: tex.string, display: true) }
                at = dollar(close + 2)
                continue
            }
            var found = dollar(i + 1)
            while let c = found, s[c - 1] == U.backslash { found = dollar(c + 1) }
            guard let close = found else { return nil }
            let digit = close + 1 < n && U.isDigit(s[close + 1])
            if close > i + 1, s[i + 1] != U.space, s[close - 1] != U.space, !digit {
                return ReadingEquation(start: i, end: close + 1, tex: U.trimmed(s[(i + 1)..<close]).string, display: false)
            }
            at = close
        }
        return nil
    }

    /// The LaTeX of a paragraph that is one equation and nothing else.
    static func paragraph(_ p: Units) -> String? {
        let n = p.count
        guard n > 1 else { return nil }
        if n > 4, p[0] == U.backslash, p[1] == U.openBracket, p[n - 2] == U.backslash, p[n - 1] == U.closeBracket {
            for i in 0..<(n - 2) where p[i] == U.backslash && p[i + 1] == U.closeBracket { return nil }
            let tex = U.trimmed(p[2..<(n - 2)])
            return tex.isEmpty ? nil : tex.string
        }
        guard p[0] == U.dollar, let m = next(in: p), m.start == 0, m.end == n else { return nil }
        return m.tex
    }

    private static let strongMath = Set("〈〉⟨⟩∆∂ˆ†∑∏∫√ℏ".utf16)
    private static let math = strongMath.union("±×÷≈≠≡≤≥ωθφχψΨΦΩαβγδεσρλμνπ∞′″|".utf16)
    private static let operators = Set("=+−^_/-".utf16)

    /// What the text layer of a PDF makes of a typeset equation: mostly
    /// symbols and one-letter words.
    static func isSymbols(_ p: Units) -> Bool {
        guard p.count >= 8, p.count <= 500 else { return false }
        var strong = false
        var symbols = 0
        for c in p {
            if c > 0x7a, math.contains(c) { symbols += 1 }
            if operators.contains(c) { symbols += 1 }
            if c > 0x7f, strongMath.contains(c) { strong = true }
        }
        guard strong, symbols >= 6 else { return false }
        var words = 0
        var short = 0
        var letters = 0
        for i in 0...p.count {
            guard i == p.count || p[i] == U.space else {
                if (97...122).contains(p[i] | 32) { letters += 1 }
                continue
            }
            words += 1
            if letters <= 2 { short += 1 }
            letters = 0
        }
        return Double(short) / Double(words) > 0.55
    }

    // MARK: In plain characters

    private static func table(_ pairs: KeyValuePairs<String, String>) -> [Units: Units] {
        Dictionary(uniqueKeysWithValues: pairs.map { (Units($0.key), Units($0.value)) })
    }

    private static let names: [Units: Units] = {
        let greek: KeyValuePairs<String, String> = [
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ",
            "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ",
            "tau": "τ", "upsilon": "υ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω", "Gamma": "Γ", "Delta": "Δ",
            "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        ]
        let symbols: KeyValuePairs<String, String> = [
            "hbar": "ℏ", "infty": "∞", "partial": "∂", "nabla": "∇", "pm": "±", "mp": "∓", "times": "×", "cdot": "·", "approx": "≈", "simeq": "≃",
            "sim": "∼", "propto": "∝", "equiv": "≡", "neq": "≠", "leq": "≤", "geq": "≥", "ll": "≪", "gg": "≫", "int": "∫", "oint": "∮", "sum": "∑",
            "prod": "∏", "otimes": "⊗", "oplus": "⊕", "dagger": "†", "dag": "†", "ast": "∗", "star": "⋆", "perp": "⊥", "rightarrow": "→", "to": "→",
            "Rightarrow": "⇒", "leftrightarrow": "↔", "langle": "⟨", "rangle": "⟩", "ell": "ℓ", "prime": "′", "degree": "°", "circ": "∘",
            "bullet": "•", "ldots": "…", "cdots": "⋯", "dots": "…", "quad": " ", "qquad": " ",
        ]
        return table(greek).merging(table(symbols)) { greek, _ in greek }
    }()

    private static func letters(_ from: String, _ to: String) -> [UInt16: UInt16] {
        Dictionary(uniqueKeysWithValues: zip(from.utf16, to.utf16))
    }
    private static let raised = letters("0123456789+-ni", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿⁱ")
    private static let lowered = letters("0123456789+-aeijkmnoprstux", "₀₁₂₃₄₅₆₇₈₉₊₋ₐₑᵢⱼₖₘₙₒₚᵣₛₜᵤₓ")

    private static func all(_ s: ArraySlice<UInt16>, in table: [UInt16: UInt16]) -> Units? {
        var out = Units()
        for c in s {
            guard let m = table[c] else { return nil }
            out.append(m)
        }
        return out.isEmpty ? nil : out
    }

    /// In brackets when it is more than one thing.
    private static func group(_ s: ArraySlice<UInt16>) -> Units {
        let t = U.trimmed(s)
        let several = t.contains { U.isSpace($0) || $0 == 0x2b || $0 == 0x3d || $0 == 0x2f || $0 == 0x2212 || $0 == 0x2d }
        return several ? [U.openParen] + t + [0x29] : t
    }

    /// Goes through `s` once; `match` answers at each place with what to put
    /// there and where to go on, or nil to keep the character.
    private static func pass(_ s: Units, _ match: (Int) -> (Units, Int)?) -> Units {
        var out = Units()
        out.reserveCapacity(s.count)
        var i = 0
        while i < s.count {
            if let (new, end) = match(i) {
                out += new
                i = end
            } else {
                out.append(s[i])
                i += 1
            }
        }
        return out
    }

    /// The letters after a backslash at `i`, and where they end.
    private static func command(_ s: Units, _ i: Int) -> (name: Units, end: Int)? {
        guard s[i] == U.backslash else { return nil }
        var j = i + 1
        while j < s.count, U.isLetter(s[j]) { j += 1 }
        return j > i + 1 ? (Units(s[(i + 1)..<j]), j) : nil
    }

    /// `{…}` at `i` without braces inside.
    private static func braces(_ s: Units, _ i: Int) -> (inside: ArraySlice<UInt16>, end: Int)? {
        guard i < s.count, s[i] == U.openBrace else { return nil }
        var k = i + 1
        while k < s.count, s[k] != U.openBrace, s[k] != U.closeBrace { k += 1 }
        guard k < s.count, s[k] == U.closeBrace else { return nil }
        return (s[(i + 1)..<k], k + 1)
    }

    /// `\name{…}` for the names given.
    private static func replace(_ s: Units, _ wanted: Set<Units>, _ make: (ArraySlice<UInt16>) -> Units?) -> Units {
        pass(s) { i in
            guard let c = command(s, i), wanted.contains(c.name), let b = braces(s, c.end), let new = make(b.inside) else { return nil }
            return (new, b.end)
        }
    }

    private static func set(_ names: String) -> Set<Units> { Set(names.split(separator: " ").map { Units(String($0)) }) }
    private static let hat = set("hat widehat"), tilde = set("tilde widetilde"), bar = set("bar"), dot = set("dot")
    private static let plainGroups = set("mathrm mathbf mathcal mathbb mathit text boldsymbol operatorname vec hat bar tilde widehat widetilde overline")
    private static let frac = set("frac dfrac tfrac"), sqrt = set("sqrt"), braket = set("braket"), ket = set("ket"), bra = set("bra")
    private static let dagger = set("dagger dag"), leftRight = set("left right")
    private static let oneHat = set("hat widehat"), oneTilde = set("tilde"), oneBar = set("bar"), oneVec = set("vec")

    /// An equation in plain characters: readable, not typeset (search,
    /// quotes, a page without KaTeX).
    public static func text(_ tex: String) -> String {
        var s = U.trimmed(Units(tex))
        if s.count > 4000 { s = Units(s.prefix(4000)) }
        let commands = s.contains(U.backslash)
        if commands {
            s = pass(s) { i in command(s, i).flatMap { leftRight.contains($0.name) ? ([], $0.end) : nil } }
            s = pass(s) { i in
                guard s[i] == U.backslash, i + 1 < s.count, [0x2c, 0x3b, 0x21, 0x3a].contains(s[i + 1]) else { return nil }
                return ([U.space], i + 2)
            }
        }
        // From the innermost braces outwards.
        for _ in 0..<6 {
            let before = s
            func accent(_ names: Set<Units>, _ mark: UInt16) { s = replace(s, names) { $0.count == 1 ? Units($0) + [mark] : nil } }
            let grouped = s.contains(U.openBrace)
            if grouped, commands {
                accent(hat, 0x302)
                accent(tilde, 0x303)
                accent(bar, 0x304)
                accent(dot, 0x307)
                s = replace(s, plainGroups) { Units($0) }
                let t = s
                s = pass(t) { i in
                    guard let c = command(t, i), frac.contains(c.name), let x = braces(t, c.end), let y = braces(t, x.end) else { return nil }
                    return (group(x.inside) + [0x2f] + group(y.inside), y.end)
                }
                s = replace(s, sqrt) { [0x221a, U.openParen] + $0 + [0x29] }
                s = replace(s, braket) { b in
                    guard let bar = b.firstIndex(of: U.pipe) else { return nil }
                    return [0x27e8] + b[b.startIndex..<bar] + [U.pipe] + b[(bar + 1)...] + [0x27e9]
                }
                s = replace(s, ket) { [U.pipe] + $0 + [0x27e9] }
                s = replace(s, bra) { [0x27e8] + $0 + [U.pipe] }
            }
            if commands, s.contains(U.caret) {
                let t = s
                s = pass(t) { i in
                    guard t[i] == U.caret, i + 1 < t.count else { return nil }
                    let at = t[i + 1] == U.openBrace ? i + 2 : i + 1
                    guard at < t.count, let c = command(t, at), dagger.contains(c.name) else { return nil }
                    return ([0x2020], c.end < t.count && t[c.end] == U.closeBrace ? c.end + 1 : c.end)
                }
            }
            if grouped {
                for (mark, table) in [(U.caret, raised), (U.underscore, lowered)] {
                    let t = s
                    s = pass(t) { i in
                        guard t[i] == mark, let b = braces(t, i + 1) else { return nil }
                        return (all(b.inside, in: table) ?? [mark, U.openParen] + b.inside + [0x29], b.end)
                    }
                }
            }
            if s == before { break }
        }
        if commands {
            /// `\hat x`
            func one(_ names: Set<Units>, _ mark: UInt16?) {
                let t = s
                s = pass(t) { i in
                    guard let c = command(t, i), names.contains(c.name) else { return nil }
                    var k = c.end
                    while k < t.count, U.isSpace(t[k]) { k += 1 }
                    guard k > c.end, k < t.count, U.isLetter(t[k]) else { return nil }
                    return ([t[k]] + (mark.map { [$0] } ?? []), k + 1)
                }
            }
            one(oneHat, 0x302)
            one(oneTilde, 0x303)
            one(oneBar, 0x304)
            one(oneVec, nil)
            s = pass(s) { i in command(s, i).flatMap { sqrt.contains($0.name) ? ([0x221a], $0.end) : nil } }
        }
        for (mark, table) in [(U.caret, raised), (U.underscore, lowered)] where s.contains(mark) {
            s = pass(s) { i in
                guard s[i] == mark, i + 1 < s.count, !U.isSpace(s[i + 1]), s[i + 1] != U.openParen, s[i + 1] != U.backslash else { return nil }
                return (table[s[i + 1]].map { [$0] } ?? [mark, s[i + 1]], i + 2)
            }
        }
        if commands { s = pass(s) { i in command(s, i).map { (names[$0.name] ?? $0.name, $0.end) } } }
        s = U.squeezed(s.lazy.filter { $0 != U.openBrace && $0 != U.closeBrace })
        return s.isEmpty ? "▢" : s.string
    }
}

// MARK: - Aloud

extension ReadingMath {
    private static let said: [String: String] = [
        "=": "equals", "+": "plus", "-": "minus", "\u{2212}": "minus", "/": "over", "<": "is less than", ">": "is greater than", "*": "times", "!": "factorial",
        "hbar": "h bar", "infty": "infinity", "partial": "d", "nabla": "del", "pm": "plus or minus", "mp": "minus or plus", "times": "times", "cdot": "times",
        "approx": "is about", "simeq": "is about", "sim": "is of the order of", "propto": "is proportional to", "equiv": "is identical to",
        "neq": "is not equal to", "ne": "is not equal to", "leq": "is at most", "le": "is at most", "geq": "is at least", "ge": "is at least",
        "ll": "is much less than", "gg": "is much greater than", "int": "the integral of", "oint": "the closed integral of", "sum": "the sum of",
        "prod": "the product of", "otimes": "tensor", "oplus": "direct sum", "dagger": "dagger", "dag": "dagger", "ast": "star", "star": "star",
        "rightarrow": "goes to", "to": "goes to", "Rightarrow": "implies", "leftrightarrow": "is equivalent to", "ell": "l", "prime": "prime", "degree": "degrees",
        "circ": "degrees", "ldots": "and so on", "cdots": "and so on", "dots": "and so on", "in": "in", "varepsilon": "epsilon", "varphi": "phi", "vartheta": "theta",
        "langle": "", "rangle": "", "quad": "", "qquad": "", "left": "", "right": "", "displaystyle": "", "perp": "perpendicular", "bullet": "",
    ]

    /// An equation in words: "E equals h bar omega". Good for short ones; what
    /// it doesn't know it leaves out.
    public static func spoken(_ tex: String) -> String {
        let brackets = Set("[]()|&~".utf16)
        let s = tex.utf16.prefix(1200).map { brackets.contains($0) ? U.space : $0 }
        var i = 0
        let words = phrase(s, &i, 0).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? "equation" : words
    }

    /// Up to the brace that closes this group.
    private static func phrase(_ s: Units, _ i: inout Int, _ depth: Int) -> String {
        var out: [String] = []
        while i < s.count {
            if s[i] == U.closeBrace {
                i += 1
                break
            }
            if s[i] == U.caret || s[i] == U.underscore {
                let up = s[i] == U.caret
                i += 1
                let what = one(s, &i, depth)
                switch (up, what) {
                case (true, "2"): out.append("squared")
                case (true, "3"): out.append("cubed")
                case (true, "dagger"), (true, "prime"), (true, "star"), (true, "times"), (true, "degrees"): out.append(what)
                case (true, _): out.append("to the \(what)")
                case (false, _): out.append(what)
                }
                continue
            }
            out.append(one(s, &i, depth))
        }
        return out.joined(separator: " ")
    }

    /// The next thing: a group, a command with what belongs to it, a number, a sign.
    private static func one(_ s: Units, _ i: inout Int, _ depth: Int) -> String {
        while i < s.count, U.isSpace(s[i]) { i += 1 }
        guard i < s.count, depth < 12 else {
            i = s.count
            return ""
        }
        if s[i] == U.openBrace {
            i += 1
            return phrase(s, &i, depth + 1)
        }
        if s[i] == U.backslash {
            guard let c = command(s, i) else {
                i = min(s.count, i + 2)
                return ""
            }
            i = c.end
            let name = c.name.string
            switch name {
            case "frac", "dfrac", "tfrac":
                let top = one(s, &i, depth + 1)
                return "\(top) over \(one(s, &i, depth + 1))"
            case "sqrt": return "the square root of \(one(s, &i, depth + 1))"
            case "hat", "widehat": return one(s, &i, depth + 1) + " hat"
            case "tilde", "widetilde": return one(s, &i, depth + 1) + " tilde"
            case "bar", "overline": return one(s, &i, depth + 1) + " bar"
            case "vec": return "vector " + one(s, &i, depth + 1)
            case "dot": return one(s, &i, depth + 1) + " dot"
            case "ket": return "ket " + one(s, &i, depth + 1)
            case "bra": return "bra " + one(s, &i, depth + 1)
            case "mathrm", "mathbf", "mathcal", "mathbb", "mathit", "text", "boldsymbol", "operatorname", "braket":
                // (a word in letters stays a word)
                while i < s.count, U.isSpace(s[i]) { i += 1 }
                if let b = braces(s, i), b.inside.allSatisfy({ U.isLetter($0) || U.isSpace($0) }) {
                    i = b.end
                    return b.inside.string
                }
                return one(s, &i, depth + 1)
            default: return said[name] ?? name
            }
        }
        if U.isDigit(s[i]) {
            let from = i
            while i < s.count, U.isDigit(s[i]) || (s[i] == 0x2e && i + 1 < s.count && U.isDigit(s[i + 1])) { i += 1 }
            return s[from..<i].string
        }
        let from = i
        i += UTF16.isLeadSurrogate(s[i]) && i + 1 < s.count ? 2 : 1
        let c = s[from..<i].string
        return said[c] ?? c
    }
}
