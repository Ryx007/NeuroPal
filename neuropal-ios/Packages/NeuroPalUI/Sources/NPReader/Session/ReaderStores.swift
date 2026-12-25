import Foundation
import NPCore
import NPReading

/// What the reader and the library keep on this device. Screenshots and
/// previews (`-NPMock 1`) get their own, empty at every launch.
@MainActor
enum ReaderStores {
    static let settings = DebugLaunch.mock ? ReaderSettingsStore(defaults: nil) : .shared

    /// Writes to the shelf, one after the other and never on the main thread.
    nonisolated static let disk = DispatchQueue(label: "io.neuropal.shelf", qos: .utility)

    /// Whose shelf it is (one per account).
    private static let shelves = DocumentShelves(
        base: DebugLaunch.mock ? FileManager.default.temporaryDirectory.appending(path: "np-mock-library/\(UUID().uuidString)")
            : URL.applicationSupportDirectory.appending(path: "NeuroPal Library"),
        defaults: DebugLaunch.mock ? nil : .standard, later: { work in disk.async(execute: work) })

    /// The signed-in account's.
    static var shelf: DocumentShelf { shelves.current }

    /// True when it isn't the account of before.
    static func use(server: String, user: String) -> Bool { shelves.use(server: server, user: user) }

    /// The session ended, whether anything was opened in it or not (a 401 at
    /// the start).
    /// - Parameter left: the person signed out or deleted the account.
    static func endAccount(left: Bool) { left ? shelves.leave() : shelves.wait() }

    // MARK: The library's list, for when there is no connection

    private nonisolated static let list = "library"

    nonisolated static func save(_ documents: [NPDocument], on shelf: DocumentShelf) {
        disk.async {
            guard let data = try? JSONEncoder.neuropal.encode(documents) else { return }
            shelf.saveList(list, data)
        }
    }

    nonisolated static func library(on shelf: DocumentShelf) -> [NPDocument]? {
        shelf.list(list).flatMap { try? JSONDecoder.neuropal.decode([NPDocument].self, from: $0) }
    }
}
