// Which language a text is in, for the voice and the page. Ported from
// packages/reader/src/text.js (detectLanguage).
import Foundation

public enum ReadingLanguage {
    private static let common: [(code: String, words: Set<String>)] = [
        ("en", "the of and to in is that for with as are this be by on from we which it an can not"),
        ("it", "di che la il è per una un in con non del della le si sono dei nel come da più questo"),
        ("de", "der die und das ist von mit den für auf ein eine dem nicht im zu des sich wird auch werden"),
        ("fr", "de la le et les des est une un dans que pour en par sur du qui avec pas sont cette"),
        ("es", "de la que el en y los las del se por con una para es un como más al sus este"),
        ("pt", "de que o a e do da em um para os uma com não no na se por mais as dos"),
        ("nl", "de het een van en in is dat op te met voor zijn niet aan er ook als bij door"),
    ].map { ($0.0, Set($0.1.split(separator: " ").map(String.init))) }

    private static let scripts: [(code: String, units: ClosedRange<UInt16>)] = [
        ("ru", 0x0400...0x04ff), ("el", 0x0370...0x03ff), ("he", 0x0590...0x05ff), ("ar", 0x0600...0x06ff), ("hi", 0x0900...0x097f),
        ("bn", 0x0980...0x09ff), ("ta", 0x0b80...0x0bff), ("ja", 0x3040...0x30ff), ("ko", 0xac00...0xd7af), ("zh", 0x4e00...0x9fff),
    ]

    /// "en", "it", …, or nil when it can't be told. Looks at 1 500 words from
    /// the middle on (the start of a paper is names and addresses).
    public static func detect(_ words: [String]) -> String? {
        let from = max(0, min(words.count / 3, words.count - 1500))
        let sample = words[from..<min(words.count, from + 1500)]
        guard !sample.isEmpty else { return nil }
        var letters = scripts.map { _ in 0 }
        var latin = 0
        var hits = common.map { _ in 0 }
        var different = common.map { _ in Set<String>() }
        for raw in sample {
            let w = raw.lowercased()
            for (i, c) in common.enumerated() where c.words.contains(w) {
                hits[i] += 1
                different[i].insert(w)
            }
            let u = Units(raw)
            guard !u.isEmpty else { continue }
            let c = u[u.count / 2]
            if (65...122).contains(c) || (0xc0...0x24f).contains(c) {
                latin += 1
            } else if let k = scripts.firstIndex(where: { $0.units.contains(c) }) {
                letters[k] += 1
            }
        }
        let most = letters.max() ?? 0
        if most > latin, let script = letters.firstIndex(of: most) {
            return letters[7] * 10 > most ? "ja" : scripts[script].code
        }
        let order = hits.indices.sorted { (hits[$1], $0) < (hits[$0], $1) }
        let i = order[0]
        let best = Double(hits[i])
        // (not one word many times: "y" is Spanish, and an axis)
        return different[i].count >= 3 && best >= Double(sample.count) * 0.08 && best >= Double(hits[order[1]]) * 1.15 ? common[i].code : nil
    }
}
