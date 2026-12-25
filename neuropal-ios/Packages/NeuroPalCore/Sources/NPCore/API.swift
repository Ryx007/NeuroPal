import Foundation
import NPReading

/// Everything the app asks the NeuroPal server. Two implementations:
/// `HTTPNeuroPalAPI` (the real server) and `MockNeuroPalAPI` (offline
/// fixtures — previews, screenshots, the -NPMock launch argument).
///
/// The methods are grouped by domain; each domain's HTTP and mock code lives
/// in its own extension file (HTTP/HTTPNeuroPalAPI+<Domain>.swift,
/// Mock/MockNeuroPalAPI+<Domain>.swift), owned by the feature that uses it.
public protocol NeuroPalAPI: AnyObject, Sendable {
    /// The server origin, e.g. https://api.ryx007.work (no trailing slash, no /api).
    var host: URL { get }
    /// The session token sent as `Authorization: Bearer …` (nil = signed out
    /// or a local-mode server). Set by AppSession.
    var token: String? { get set }

    // MARK: Account (HTTP/HTTPNeuroPalAPI+Account.swift)
    func authConfig() async throws -> AuthConfig
    func login(email: String, password: String) async throws -> AuthResult
    func register(email: String, password: String, name: String?, inviteCode: String?) async throws -> AuthResult
    func me() async throws -> MeResult
    func logoutEverywhere() async throws
    /// Returns the new session token (every other session ends).
    func changePassword(current: String, new: String) async throws -> String
    /// The account and everything in it goes, at once and for good. A wrong
    /// password is `.forbidden`.
    func deleteAccount(password: String) async throws
    /// nil = never saved on the server.
    func appearance() async throws -> JSONValue?
    /// Throws `APIError.staleAppearance(stored)` when the server holds a newer copy.
    func putAppearance(_ appearance: JSONValue) async throws -> JSONValue

    // MARK: Documents (HTTP/HTTPNeuroPalAPI+Documents.swift)
    func documents(query: String?) async throws -> [NPDocument]
    func document(id: String) async throws -> NPDocument
    func upload(fileURL: URL, title: String?) async throws -> NPDocument
    /// The same upload as a request and a file with its body (the caller
    /// deletes it), for a transfer that goes on while the app is asleep.
    /// Nil: only `upload` works here.
    func uploadParts(fileURL: URL, title: String?) throws -> (request: URLRequest, body: URL)?
    func renameDocument(id: String, title: String, subtitle: String?) async throws -> NPDocument
    func deleteDocument(id: String) async throws
    /// POST /api/documents/:id/reingest — read a document again (a failed
    /// one resumes where it stopped). It goes back to `pending`.
    func reingestDocument(id: String) async throws
    /// Throws `.server(status: 409, …)` while there is no text yet.
    func documentText(id: String) async throws -> DocumentText
    func readingProgress(id: String) async throws -> ReadingProgress
    /// The answer is what the server holds now (a newer place of another device wins).
    @discardableResult
    func saveReadingProgress(id: String, _ update: ReadingProgressUpdate) async throws -> ReadingProgress
    /// Sends changed marks, gets the whole list (at most `MarksState.batch` at a time).
    func syncAnnotations(documentID: String, _ items: [ReadingAnnotation]) async throws -> [ReadingAnnotation]
    func ask(documentID: String, question: String, threadID: String?) async throws -> QueryAnswer
    func chat(documentID: String, threadID: String?) async throws -> [ChatMessage]
    func study(documentID: String, _ request: StudyRequest) async throws -> QueryAnswer
    func flashcards(documentID: String, count: Int) async throws -> [StudyDeck.Card]
    /// What came before this place. `chapter`: EPUB only.
    func recap(documentID: String, chapter: Int?, word: Int) async throws -> Recap
    /// A page of a pdf/arxiv document as a picture (JPEG).
    func pageImage(documentID: String, page: Int) async throws -> Data
    /// The document's cover (JPEG, PNG …); not found when it has none.
    func cover(documentID: String, width: Int) async throws -> Data
    func epubManifest(documentID: String) async throws -> EpubManifest
    /// A file of an EPUB, by its name in the book.
    func epubFile(documentID: String, path: String) async throws -> Data
    func epubSearch(documentID: String, query: String) async throws -> BookSearch
    func ticket(documentID: String) async throws -> DocTicket
    /// The address of the folder a file of an EPUB is in, for the pictures the
    /// page loads by itself (it can't send the session): the ticket sits in
    /// the path, so every relative address inherits it.
    func epubFolder(documentID: String, of path: String, ticket: String?) -> URL

    // MARK: Pal (HTTP/HTTPNeuroPalAPI+Pal.swift)
    func palBreakdown(task: String) async throws -> PalBreakdown
    func palChat(message: String, context: PalChatContext?) async throws -> PalChatReply
    func clearPalChat() async throws

    // MARK: Day (HTTP/HTTPNeuroPalAPI+Day.swift)
    /// Sends this device's day and returns the merged one (docs/DAY-SYNC.md
    /// §3). A 401 is thrown as `.server(status: 401)` and never ends the
    /// session: this runs in the background.
    func syncDay(_ day: JSONValue) async throws -> JSONValue
}

public extension NeuroPalAPI {
    // A server without these routes (and the tests' stand-ins).
    func uploadParts(fileURL: URL, title: String?) throws -> (request: URLRequest, body: URL)? { nil }
    func reingestDocument(id: String) async throws { throw APIError.notFound }
    func deleteAccount(password: String) async throws { throw APIError.notFound }
    func syncAnnotations(documentID: String, _ items: [ReadingAnnotation]) async throws -> [ReadingAnnotation] { throw APIError.notFound }
    func study(documentID: String, _ request: StudyRequest) async throws -> QueryAnswer { throw APIError.notFound }
    func flashcards(documentID: String, count: Int) async throws -> [StudyDeck.Card] { throw APIError.notFound }
    func recap(documentID: String, chapter: Int?, word: Int) async throws -> Recap { throw APIError.notFound }
    func pageImage(documentID: String, page: Int) async throws -> Data { throw APIError.notFound }
    func cover(documentID: String, width: Int) async throws -> Data { throw APIError.notFound }
    func epubFile(documentID: String, path: String) async throws -> Data { throw APIError.notFound }
    func epubSearch(documentID: String, query: String) async throws -> BookSearch { throw APIError.notFound }
    func epubFolder(documentID: String, of path: String, ticket: String?) -> URL { host }
}

public enum APIError: Error, Equatable, Sendable, LocalizedError {
    /// No network / server unreachable / timed out.
    case offline
    /// 401 on a request that carried this session's token: the session is over.
    case unauthorized
    /// 403 (wrong invite, forbidden).
    case forbidden(String)
    case notFound
    /// 409 on PUT /api/me/appearance: the server's copy is newer — adopt it.
    case staleAppearance(JSONValue)
    /// 429 — wait `retryAfter` seconds.
    case rateLimited(retryAfter: Int?)
    /// Any other non-2xx: status code + the server's `{error}` message.
    case server(status: Int, message: String)
    /// A 2xx whose body didn't decode.
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .offline: return "Can't reach the server right now."
        case .unauthorized: return "Your session has ended. Sign in again."
        case .forbidden(let m): return m.isEmpty ? "That isn't allowed." : m
        case .notFound: return "Not found."
        case .staleAppearance: return "Your look changed on another device."
        case .rateLimited(let s): return s.map { "Too many tries. Wait \($0) seconds." } ?? "Too many tries. Wait a moment."
        case .server(_, let m): return m.isEmpty ? "Something went wrong on the server." : m
        case .decoding: return "The server sent something unexpected."
        }
    }
}

public extension JSONDecoder {
    /// Dates as the server sends them: ISO-8601, with or without fractional seconds.
    static var neuropal: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            if let date = NPDateFormat.parse(s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "bad date \(s)")
        }
        return d
    }
}

public extension JSONEncoder {
    static var neuropal: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(NPDateFormat.string(date))
        }
        return e
    }
}

public enum NPDateFormat {
    public static func parse(_ s: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFraction.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: s)
    }

    public static func string(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}

public extension NeuroPalAPI {
    /// Default: a server without day sync.
    func syncDay(_ day: JSONValue) async throws -> JSONValue { throw APIError.notFound }
}
