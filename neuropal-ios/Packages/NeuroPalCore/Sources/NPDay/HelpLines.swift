import Foundation

/// Someone to call: in the calming steps, and under Pal's careful answer.
public struct HelpLine: Hashable, Sendable, Identifiable {
    public let name: String
    /// As printed: "02 2327 2327".
    public let number: String
    /// What to dial, from any country: "+390223272327".
    public let dial: String
    public let note: String

    public var id: String { dial }
    public var url: URL? { URL(string: "tel:\(dial)") }
}

/// The same numbers and words as `HELP_LINES` in packages/care. Nothing here
/// is fetched: they are there without a connection.
public enum HelpLines {
    public static let all: [HelpLine] = [
        HelpLine(name: "Emergency", number: "112", dial: "112", note: "All of the EU, day and night"),
        HelpLine(name: "Telefono Amico Italia", number: "02 2327 2327", dial: "+390223272327", note: "Someone to listen, every day"),
    ]

    public static let elsewhere = "Elsewhere, call your local emergency number."
}
