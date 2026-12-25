/// A text field that grows takes Return as a new line. Where Return means
/// "done", this tells when it was pressed after the last word.
public enum ReturnKey {
    /// The text without the line break, or nil when something else happened.
    /// Return also takes the keyboard's correction, so the last word may have
    /// changed with it (into two: "alot"). More than that was pasted, and a
    /// paste is never sent off by itself.
    public static func pressed(_ old: String, _ new: String) -> String? {
        func breaks(_ s: String) -> Int { s.filter(\.isNewline).count }
        guard new.hasSuffix("\n"), breaks(new) == breaks(old) + 1 else { return nil }
        let text = new.dropLast()
        let before = old[..<(old.lastIndex(where: \.isWhitespace) ?? old.startIndex)]
        guard text.hasPrefix(before), text.dropFirst(before.count).split(whereSeparator: \.isWhitespace).count <= 2 else { return nil }
        return String(text)
    }
}
