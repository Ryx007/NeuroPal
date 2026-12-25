import Foundation
import NPCore
import NPTokens

/// day.json on disk, shared by two processes: the app (DayStore) and the
/// widget extension (its check-in button and its timelines). Every
/// read-change-write goes through `update`, under a file coordinator, so
/// neither writes over the other's change.
public enum DayFile {
    /// day.json in the shared App Group container.
    public static var url: URL { SharedContainer.url(DayStore.fileName) }

    /// What is on disk.
    enum Contents {
        /// No file: a first start.
        case nothing
        /// A day; `old`: written before day sync, so it was just migrated.
        case day(DayData, old: Bool)
        /// A file that isn't a day (cut short, overwritten).
        case damaged
        /// A file that can't be read right now: the device hasn't been
        /// unlocked since it started. Never a reason to write.
        case closed
    }

    static func read(_ url: URL) -> Contents {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .closed : .nothing
        }
        guard let o = (try? JSONDecoder().decode(JSONValue.self, from: data))?.objectValue else { return .damaged }
        return .day(DayData(save: o, now: Date(), calendar: .current), old: o["v"] == nil)
    }

    public static func load(from url: URL = DayFile.url) -> DayData? {
        if case .day(let day, _) = read(url) { return day }
        return nil
    }

    /// Atomic: a reader never sees half a file. On its own it replaces the
    /// file; to change the day, use `update`.
    static func save(_ day: DayData, to url: URL) {
        guard let data = try? JSONEncoder().encode(day) else { return }
        #if os(iOS)
        // Readable by the widget after the first unlock, even while locked.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: [.atomic])
        #endif
    }

    /// Read, change, write. `change` gets the file's day (nil when there is
    /// none yet) and returns the day to write. A damaged file is put aside
    /// first, never written over. nil when the file is closed: nothing was
    /// changed.
    @discardableResult
    static func update(at url: URL = DayFile.url, _ change: (DayData?) -> DayData) -> DayData? {
        func run(_ url: URL) -> DayData? {
            let found: DayData?
            var old = false
            switch read(url) {
            case .closed: return nil
            case .nothing: found = nil
            case .day(let day, let wasOld): (found, old) = (day, wasOld)
            case .damaged:
                putAside(url)
                found = nil
            }
            let next = change(found)
            if old || next != found { save(next, to: url) }
            return next
        }
        var result: DayData??
        var failure: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forMerging, error: &failure) { u in
            result = .some(run(u))
        }
        // The coordinator couldn't run (it shouldn't happen): the change still
        // lands, uncoordinated, rather than being dropped.
        return result ?? run(url)
    }

    /// Moves a damaged file next to itself, `day-damaged.json`: what was in it
    /// can still be looked at. One is kept, the latest.
    static func putAside(_ url: URL) {
        let aside = asideURL(url)
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
    }

    static func asideURL(_ url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: "\(url.deletingPathExtension().lastPathComponent)-damaged.json")
    }

    /// Where the day of an account that isn't signed in waits for them.
    static func awayURL(_ url: URL, _ account: String) -> URL {
        url.deletingLastPathComponent().appending(path: "\(url.deletingPathExtension().lastPathComponent)-of-\(account).json")
    }

    /// A check-in from a widget button: the app's own rule, straight into the file.
    @discardableResult
    public static func recordCheckIn(_ state: NervousState, at: Date = Date(), url: URL = DayFile.url) -> DayData? {
        update(at: url) { disk in
            var day = disk ?? .starter
            day.recordCheckIn(state, at: at, now: at)
            return day
        }
    }
}
