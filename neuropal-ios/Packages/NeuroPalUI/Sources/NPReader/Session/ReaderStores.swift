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

    private nonisolated static let folderKey = "np.library.folder"
    private nonisolated static let base = DebugLaunch.mock ? FileManager.default.temporaryDirectory.appending(path: "np-mock-library")
        : URL.applicationSupportDirectory.appending(path: "NeuroPal Library")

    private static func folder() -> String {
        if !DebugLaunch.mock, let name = UserDefaults.standard.string(forKey: folderKey) { return name }
        return newFolder()
    }

    private static func newFolder() -> String {
        let name = UUID().uuidString
        if !DebugLaunch.mock { UserDefaults.standard.set(name, forKey: folderKey) }
        return name
    }

    /// The signed-in account's.
    private(set) static var shelf = DocumentShelf(root: base.appending(path: folder()))

    /// The session ended, whether anything was opened in it or not (a 401 at
    /// the start): nothing more is written, and what is there is deleted.
    static func endAccount() {
        shelf.end()
        let name = newFolder()
        shelf = DocumentShelf(root: base.appending(path: name))
        disk.async { DocumentShelf.removeOthers(in: base, but: name) }
    }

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
