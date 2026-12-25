import Foundation

/// What's being read — reading.json in the shared container. The reader
/// writes it; Home's "Continue reading" and the widgets read it.
public struct ReadingSnapshot: Codable, Hashable, Sendable {
    public static let fileName = "reading.json"
    /// The document's own cover beside it, when it has one (a picture as the
    /// server sent it); without it one is drawn from the title.
    public static let coverName = "reading-cover"

    public var documentID: String
    public var title: String
    public var author: String?
    /// The chapter the person is in.
    public var chapter: String?
    /// Reading time left, in minutes, at their own speed.
    public var minutesLeft: Int?
    /// Reading progress 0…1.
    public var progress: Double
    public var updatedAt: Date

    public init(documentID: String, title: String, author: String? = nil, chapter: String? = nil, minutesLeft: Int? = nil,
                progress: Double, updatedAt: Date = Date()) {
        self.documentID = documentID
        self.title = title
        self.author = author
        self.chapter = chapter
        self.minutesLeft = minutesLeft
        self.progress = progress
        self.updatedAt = updatedAt
    }

    public static func load() -> ReadingSnapshot? { SharedContainer.read(ReadingSnapshot.self, from: fileName) }
    public func save() { SharedContainer.write(self, to: Self.fileName) }
}
