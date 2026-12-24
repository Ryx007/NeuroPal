// A document's bookmarks, highlights and notes on this device, and which of
// them the server hasn't heard of (docs/READER-UX.md §6).
import Foundation

public struct MarksState: Codable, Sendable, Equatable {
    /// At most this many go in one request.
    public static let batch = 500

    /// Tombstones included.
    public private(set) var items: [ReadingAnnotation] = []
    /// Ids changed here since the server last answered.
    public private(set) var changed: Set<String> = []

    public init() {}

    private enum Key: String, CodingKey { case items, changed }
    private struct Lossy: Decodable {
        let value: ReadingAnnotation?
        init(from decoder: any Decoder) throws { value = try? ReadingAnnotation(from: decoder) }
    }

    /// One entry that can't be read doesn't take the others with it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        items = try c.decode([Lossy].self, forKey: .items).compactMap(\.value)
        changed = (try? c.decode(Set<String>.self, forKey: .changed)) ?? []
    }

    public var live: [ReadingAnnotation] { ReadingAnnotations.live(items) }

    /// The list after something the person did (`ReadingAnnotations` makes it).
    public mutating func apply(_ next: [ReadingAnnotation]) {
        let before = Dictionary(items.map { ($0.id, $0) }) { a, _ in a }
        for a in next where before[a.id] != a { changed.insert(a.id) }
        items = next
    }

    /// What to send now; empty when the server knows everything.
    public var toSend: [ReadingAnnotation] { Array(items.lazy.filter { changed.contains($0.id) }.prefix(Self.batch)) }

    /// The server took `sent` and answered with its whole list.
    public mutating func received(_ server: [ReadingAnnotation], sent: [ReadingAnnotation]) {
        let now = Dictionary(items.map { ($0.id, $0) }) { a, _ in a }
        // Changed again while it was on its way: that still has to go.
        for a in sent where now[a.id] == a { changed.remove(a.id) }
        items = ReadingAnnotations.merge(items, server)
    }
}
