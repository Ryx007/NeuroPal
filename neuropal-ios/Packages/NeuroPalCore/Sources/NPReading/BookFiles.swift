// The files of an EPUB around a chapter: which pictures and style sheets it
// uses, putting the ones kept on this device into it (without a connection
// its equations are pictures too), and where a link leads.
import Foundation

public enum BookFiles {
    /// "OEBPS/text/ch1.xhtml" + "../img/a.png" → "OEBPS/img/a.png". Nil for
    /// anything that isn't a file of the book.
    public static func resolve(_ address: String, from chapter: String) -> String? {
        var a = Substring(address.trimmingCharacters(in: .whitespacesAndNewlines))
        if let cut = a.firstIndex(where: { $0 == "#" || $0 == "?" }) { a = a[..<cut] }
        // "data:…", "https:…", "//host"
        if a.isEmpty || a.hasPrefix("/") { return nil }
        if let colon = a.firstIndex(of: ":"), !a[..<colon].contains("/") { return nil }
        let path = a.removingPercentEncoding ?? String(a)
        var parts = chapter.split(separator: "/").dropLast().map(String.init)
        for p in path.split(separator: "/") {
            if p == "." { continue }
            if p == ".." {
                if parts.isEmpty { return nil }
                parts.removeLast()
            } else {
                parts.append(String(p))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "/")
    }

    struct Use: Equatable {
        /// The address inside its quotes, in UTF-16.
        let address: Range<Int>
        /// The whole tag.
        let tag: Range<Int>
        let file: String
        let isStyle: Bool
    }

    static func uses(_ s: Units, chapter: String) -> [Use] {
        var out: [Use] = []
        var i = 0
        while i < s.count {
            guard s[i] == 0x3c, i + 1 < s.count, U.isLetter(s[i + 1]) else {
                i += 1
                continue
            }
            var k = i + 1
            while k < s.count, U.isLetter(s[k]) || s[k] == 0x3a { k += 1 }
            let name = s[(i + 1)..<k].string.lowercased()
            let wanted = name == "img" || name == "image" || name == "svg:image" || name == "link"
            // Its attributes, to the end of the tag.
            var values: [String: Range<Int>] = [:]
            while k < s.count, s[k] != 0x3e {
                guard U.isLetter(s[k]) else {
                    // (a quoted value that belongs to no name)
                    if s[k] == 0x22 || s[k] == 0x27, let end = s[(k + 1)...].firstIndex(of: s[k]) { k = end }
                    k += 1
                    continue
                }
                let from = k
                while k < s.count, U.isLetter(s[k]) || s[k] == 0x3a || s[k] == 0x2d || U.isDigit(s[k]) { k += 1 }
                let attribute = wanted ? s[from..<k].string.lowercased() : ""
                while k < s.count, U.isSpace(s[k]) { k += 1 }
                guard k < s.count, s[k] == 0x3d else { continue }
                k += 1
                while k < s.count, U.isSpace(s[k]) { k += 1 }
                guard k < s.count, s[k] == 0x22 || s[k] == 0x27, let end = s[(k + 1)...].firstIndex(of: s[k]) else { continue }
                if wanted { values[attribute] = (k + 1)..<end }
                k = end + 1
            }
            let tag = i..<min(s.count, k + 1)
            i = tag.upperBound
            guard wanted else { continue }
            if name == "link" {
                guard let rel = values["rel"], s[rel].string.lowercased().split(separator: " ").contains("stylesheet") else { continue }
            }
            guard let at = name == "img" ? values["src"] : values["xlink:href"] ?? values["href"],
                  let file = resolve(ReadingEntities.decode(s[at]).string, from: chapter) else { continue }
            out.append(Use(address: at, tag: tag, file: file, isStyle: name == "link"))
        }
        return out
    }

    /// The pictures and style sheets a chapter uses, each once, as names in the book.
    public static func files(of xhtml: String, chapter: String) -> [String] {
        var seen = Set<String>()
        return uses(Units(xhtml), chapter: chapter).map(\.file).filter { seen.insert($0).inserted }
    }

    /// The chapter with the files there are written into it.
    /// - Parameter limit: bytes; what goes beyond it stays an address.
    public static func filled(_ xhtml: String, chapter: String, limit: Int = 8 << 20, file: (String) -> Data?) -> String {
        let s = Units(xhtml)
        var out = Units()
        var at = 0
        var room = limit
        for u in uses(s, chapter: chapter) {
            guard let data = file(u.file), data.count <= room else { continue }
            if u.isStyle {
                // (its own addresses would point to the wrong folder now)
                let css = String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(of: "url\\([^)]*\\)", with: "none", options: .regularExpression)
                    .replacingOccurrences(of: "]]>", with: "").replacingOccurrences(of: "</", with: "<\\/")
                out += s[at..<u.tag.lowerBound]
                out += Units("<style>/*<![CDATA[*/\(css)/*]]>*/</style>")
                at = u.tag.upperBound
                // `<link …></link>`
                if s[at...].starts(with: Units("</link>")) { at += 7 }
            } else if let type = pictureType(u.file) {
                out += s[at..<u.address.lowerBound]
                out += Units("data:\(type);base64,\(data.base64EncodedString())")
                at = u.address.upperBound
            } else {
                continue
            }
            room -= data.count
        }
        guard at > 0 else { return xhtml }
        return (out + s[at...]).string
    }

    private static func pictureType(_ file: String) -> String? {
        switch file.split(separator: ".").last?.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        default: return nil
        }
    }

    /// Where a link in a chapter leads inside the book: `address` as the page
    /// tells it, whole, whatever ticket it was made with.
    /// - Parameter chapters: the book's files in reading order.
    public static func target(_ address: String, chapters: [String]) -> (chapter: Int, anchor: String?)? {
        guard let url = URL(string: address) else { return nil }
        let path = url.path.split(separator: "/").map(String.init)
        guard let at = path.firstIndex(of: "epub") else { return nil }
        // "epub/<file>", or with a pass "epub/t/<pass>/<file>"
        let names = [path[(at + 1)...], path[(at + 1)...].first == "t" ? path[(at + 1)...].dropFirst(2) : []].map { $0.joined(separator: "/") }
        guard let chapter = chapters.firstIndex(where: { names.contains($0) || names.contains($0.removingPercentEncoding ?? $0) }) else { return nil }
        let anchor = url.fragment?.removingPercentEncoding ?? url.fragment
        return (chapter, anchor?.isEmpty == false ? anchor : nil)
    }
}
