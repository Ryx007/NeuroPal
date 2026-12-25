// Whose shelf it is. Every account has its own, in a folder named after its
// server and its id: what one of them kept is never shown to another nor sent
// for it, and somebody who goes between two servers finds both as they were.
//
//   signed out, account deleted   everything of the account goes
//   the server ends the session   what the server has too goes: texts, covers,
//   (it expired, the password     the library list. Places, marks and
//   was changed elsewhere)        flashcards wait, unseen: some may never have
//                                 left this device, and nobody chose to throw
//                                 them away. The same account finds them again
//   another account signs in      what waited there for the one before goes
//   to the same server
import Foundation

public final class DocumentShelves {
    /// The shelf in use: the signed-in account's, or the last one's until somebody signs in.
    public private(set) var current: DocumentShelf

    private let base: URL
    private let defaults: UserDefaults?
    private let later: (@escaping @Sendable () -> Void) -> Void
    private var name: String

    static let key = "np.library.folder"
    private static let nobody = "nobody"
    private static let gone = "gone"

    /// - Parameters:
    ///   - defaults: where the name of the shelf in use is kept; nil in previews.
    ///   - later: runs the work with files, one after the other, away from the main thread.
    public init(base: URL, defaults: UserDefaults?, later: @escaping (@escaping @Sendable () -> Void) -> Void) {
        self.base = base
        self.defaults = defaults
        self.later = later
        name = defaults?.string(forKey: Self.key) ?? Self.nobody
        current = DocumentShelf(root: base.appendingPathComponent(name))
    }

    /// The app opens for this account. True when it isn't the one of before.
    @discardableResult
    public func use(server: String, user: String) -> Bool {
        let host = DocumentShelf.safe(server), id = DocumentShelf.safe(user)
        let next = host + "/" + id
        guard next != name else { return false }
        let old = current, sameServer = name.hasPrefix(host + "/")
        change(to: next)
        later { [base] in
            if sameServer { old.end() }
            DocumentShelf.removeOthers(in: base.appendingPathComponent(host), but: id)
        }
        return true
    }

    /// Signed out here, or the account is deleted.
    public func leave() {
        let old = current
        old.end()
        // Out of the way at once; deleted now, or at the next start if the app is ended first.
        let gone = base.appendingPathComponent(Self.gone)
        try? FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        try? FileManager.default.moveItem(at: old.root, to: gone.appendingPathComponent(UUID().uuidString))
        change(to: Self.nobody)
        clean()
    }

    /// The server ended the session, or there is none at the start.
    public func wait() {
        let old = current
        current = DocumentShelf(root: old.root)
        // (what the reader was just saving still goes in first)
        later { [current] in
            old.end()
            current.removeCopies()
        }
        clean()
    }

    private func change(to next: String) {
        name = next
        if next == Self.nobody { defaults?.removeObject(forKey: Self.key) } else { defaults?.set(next, forKey: Self.key) }
        current = DocumentShelf(root: base.appendingPathComponent(next))
    }

    private func clean() {
        let gone = base.appendingPathComponent(Self.gone)
        later { try? FileManager.default.removeItem(at: gone) }
    }
}
