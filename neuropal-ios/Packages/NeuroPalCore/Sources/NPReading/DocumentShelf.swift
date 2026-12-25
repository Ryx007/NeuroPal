// What is kept on this device: opened documents (docs/READER-UX.md §6: the
// last 20, up to 200 MB, the longest unopened first out), their covers, the
// place in each and its marks. The app's own folder, not in backups,
// readable once the phone was unlocked.
//
// Whose shelf it is, DocumentShelves.swift says. When its session ends (`end`)
// it takes nothing more, whoever still holds it: a reader that is just closing,
// a download on its way.
//
// Making a shelf touches no file. Everything else reads and writes where it
// is called: never on the main thread, but for the small ones (a place).
import Foundation

public final class DocumentShelf: @unchecked Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var id: String
        /// When the server prepared the text: another time, another text.
        public var version: String?
        public var title: String
        public var openedAt: Date
        /// The person asked for it: it stays until they say otherwise.
        public var kept = false
        /// Everything needed without a connection is here.
        public var complete = false
        public var bytes = 0
    }

    /// Where the person was, as the server wants to hear it.
    public struct Place: Codable, Sendable, Equatable {
        public var place: ReadingPlace
        public var progress: Double
        public var lastWordIndex: Int
        public var lastPage: Int?
        /// The server hasn't got it yet.
        public var unsent: Bool
        /// The stamp of the server's place this device had last heard of then.
        public var heard: String?
        /// The position is a chapter and a word in it. (Nil in what earlier versions kept.)
        public var isEpub: Bool?
        public init(place: ReadingPlace, progress: Double, lastWordIndex: Int, lastPage: Int?, unsent: Bool, heard: String? = nil, isEpub: Bool? = nil) {
            self.place = place
            self.progress = progress
            self.lastWordIndex = lastWordIndex
            self.lastPage = lastPage
            self.unsent = unsent
            self.heard = heard
            self.isEpub = isEpub
        }
    }

    public let root: URL
    let maxDocuments: Int
    let maxBytes: Int
    private let lock = NSRecursiveLock()
    private var prepared = false
    private var ended = false

    public init(root: URL, maxDocuments: Int = 20, maxBytes: Int = 200 << 20) {
        self.root = root
        self.maxDocuments = maxDocuments
        self.maxBytes = maxBytes
    }

    /// The session is over: from now on nothing is kept or found here.
    public func end() { lock.withLock { ended = true } }
    public var isOver: Bool { lock.withLock { ended } }

    /// What the server has too: the documents' texts, their covers, the lists.
    func removeCopies() {
        lock.withLock { for folder in ["documents", "covers", "lists"] { try? FileManager.default.removeItem(at: url(folder)) } }
    }

    /// Deletes every shelf under `base` but the one that is used now.
    static func removeOthers(in base: URL, but name: String) {
        for old in (try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [] where old != name {
            try? FileManager.default.removeItem(at: base.appendingPathComponent(old))
        }
    }

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        var folder = root
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        #else
        let attributes: [FileAttributeKey: Any] = [:]
        #endif
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        #endif
        _ = folder
    }

    // MARK: Files

    /// A name that is safe as one part of a path, whatever it came from.
    static func safe(_ name: String) -> String {
        let plain = name.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }
        if plain, (1...80).contains(name.utf8.count) { return name }
        // FNV-1a, 64 bits
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in name.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return "x" + String(h, radix: 16)
    }

    private func url(_ parts: String...) -> URL { parts.reduce(root) { $0.appendingPathComponent(Self.safe($1)) } }

    private func write(_ data: Data, to file: URL) -> Bool {
        guard !ended else { return false }
        prepare()
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let options: Data.WritingOptions = [.atomic]
        #endif
        return (try? data.write(to: file, options: options)) != nil
    }

    private func bytes(_ file: URL) -> Data? { isOver ? nil : try? Data(contentsOf: file) }

    private func read<T: Decodable>(_ type: T.Type, _ file: URL) -> T? { bytes(file).flatMap { try? JSONDecoder().decode(type, from: $0) } }

    private func save(_ value: some Encodable, to file: URL) {
        if let data = try? JSONEncoder().encode(value) { _ = write(data, to: file) }
    }

    // MARK: Documents

    public func entry(_ id: String) -> Entry? { lock.withLock { read(Entry.self, url("documents", id, "entry")) } }

    /// Every document here, the last opened first.
    public func entries() -> [Entry] {
        lock.withLock {
            let folder = url("documents")
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.compactMap { read(Entry.self, folder.appendingPathComponent($0).appendingPathComponent("entry")) }.sorted { $0.openedAt > $1.openedAt }
        }
    }

    /// A document is being opened. With a new version what was kept of the
    /// old one goes: words would be counted differently.
    /// - Parameter version: nil when it isn't known (no connection): keep what is here.
    @discardableResult
    public func open(_ id: String, version: String?, title: String, now: Date = Date()) -> Entry {
        lock.withLock {
            var e = entry(id) ?? Entry(id: id, version: version, title: title, openedAt: now)
            if let version, let old = e.version, old != version {
                try? FileManager.default.removeItem(at: url("documents", id))
                e = Entry(id: id, version: version, title: title, openedAt: now, kept: e.kept)
            }
            e.version = version ?? e.version
            e.title = title
            e.openedAt = now
            save(e, to: url("documents", id, "entry"))
            return e
        }
    }

    private func change(_ id: String, _ body: (inout Entry) -> Void) {
        lock.withLock {
            guard var e = entry(id) else { return }
            body(&e)
            save(e, to: url("documents", id, "entry"))
        }
    }

    public func setKept(_ id: String, _ kept: Bool) { change(id) { $0.kept = kept } }
    public func setComplete(_ id: String) { change(id) { $0.complete = true } }

    public func data(_ id: String, _ name: String) -> Data? { bytes(url("documents", id, name)) }

    /// Keeps a file of a document that was opened. False when it isn't here (any more) or there is no room.
    @discardableResult
    public func store(_ id: String, _ name: String, _ data: Data) -> Bool {
        lock.withLock {
            guard entry(id) != nil else { return false }
            let file = url("documents", id, name)
            let before = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
            guard write(data, to: file) else { return false }
            change(id) { $0.bytes += data.count - before }
            return true
        }
    }

    public func has(_ id: String, _ name: String) -> Bool { FileManager.default.fileExists(atPath: url("documents", id, name).path) }

    /// A document's files go; its place and its marks stay (they may still have to be sent).
    public func removeFiles(_ id: String) { lock.withLock { try? FileManager.default.removeItem(at: url("documents", id)) } }

    /// Makes room: the longest unopened go first; what the person keeps, and
    /// the document that is open, stay.
    public func trim(open id: String?) {
        lock.withLock {
            var count = 0
            var bytes = 0
            for e in entries().sorted(by: { ($0.id == id || $0.kept ? 1 : 0, $0.openedAt) > ($1.id == id || $1.kept ? 1 : 0, $1.openedAt) }) {
                count += 1
                bytes += e.bytes
                if e.id != id, !e.kept, count > maxDocuments || bytes > maxBytes {
                    removeFiles(e.id)
                    bytes -= e.bytes
                }
            }
        }
    }

    /// The document is gone everywhere.
    public func forget(_ id: String) {
        lock.withLock {
            removeFiles(id)
            for folder in ["places", "marks", "decks", "covers"] { try? FileManager.default.removeItem(at: url(folder, id)) }
        }
    }

    // MARK: Places, marks, decks, covers

    private func kept<T: Decodable>(_ folder: String, _ id: String, _ type: T.Type) -> T? { lock.withLock { read(type, url(folder, id)) } }
    private func keep(_ folder: String, _ id: String, _ value: some Encodable) { lock.withLock { save(value, to: url(folder, id)) } }

    public func place(_ id: String) -> Place? { kept("places", id, Place.self) }
    public func savePlace(_ id: String, _ place: Place) { keep("places", id, place) }
    public func marks(_ id: String) -> MarksState? { kept("marks", id, MarksState.self) }
    public func saveMarks(_ id: String, _ marks: MarksState) { keep("marks", id, marks) }
    public func deck(_ id: String) -> StudyDeck? { kept("decks", id, StudyDeck.self) }
    public func saveDeck(_ id: String, _ deck: StudyDeck) { keep("decks", id, deck) }

    /// A small list of the account (the library as it was last seen).
    public func list(_ name: String) -> Data? { bytes(url("lists", name)) }
    public func saveList(_ name: String, _ data: Data) { lock.withLock { _ = write(data, to: url("lists", name)) } }

    /// Documents whose place or marks the server hasn't got.
    public func waiting() -> [String] {
        lock.withLock {
            func names(_ folder: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: url(folder).path)) ?? [] }
            return Array(Set(names("places").filter { place($0)?.unsent == true } + names("marks").filter { marks($0)?.changed.isEmpty == false }))
        }
    }

    /// - Parameter version: a cover belongs to one state of the document.
    public func cover(_ id: String, version: String) -> Data? { bytes(url("covers", id, version)) }

    public func saveCover(_ id: String, version: String, _ data: Data) {
        lock.withLock {
            try? FileManager.default.removeItem(at: url("covers", id))
            _ = write(data, to: url("covers", id, version))
        }
    }

    /// Covers of documents that aren't in the library any more.
    public func trimCovers(keeping ids: Set<String>) {
        lock.withLock {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: url("covers").path)) ?? []
            let wanted = Set(ids.map(Self.safe))
            for name in names where !wanted.contains(name) { try? FileManager.default.removeItem(at: url("covers", name)) }
        }
    }
}
