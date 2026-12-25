import Foundation

/// What one account leaves on this device, removed when its session ends
/// (`AppSession.onSessionEnd`), so the next person to sign in on it doesn't
/// see it: the place behind "Continue reading" (and its widget), downloaded
/// original PDFs and staged uploads, and the app's URL cache (page images are
/// fetched with ticket URLs). Pal's chat goes with it: `DayStore.clearChat`.
///
/// The day (day.json) stays: it belongs to the person holding the device.
/// Another account that signs in never sees it (`DaySync`).
public enum AccountTraces {
    /// In the shared container: what is being read, and its cover.
    static let sharedFiles = [ReadingSnapshot.fileName, ReadingSnapshot.coverName]

    /// Temporary files named after documents or carrying their content.
    static let temporaryPrefixes = ["np-original-", "np-download-", "np-upload-"]

    public static func remove() {
        for name in sharedFiles { SharedContainer.remove(name) }
        removeTemporaryFiles(in: FileManager.default.temporaryDirectory)
        URLCache.shared.removeAllCachedResponses()
    }

    /// Downloaded originals (np-original-<id>.pdf), unfinished downloads and
    /// upload bodies, and staged uploads (np-uploads/).
    static func removeTemporaryFiles(in folder: URL) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names where name == "np-uploads" || temporaryPrefixes.contains(where: { name.hasPrefix($0) }) {
            try? fm.removeItem(at: folder.appending(path: name))
        }
    }
}
